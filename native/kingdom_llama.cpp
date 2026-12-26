#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <llama.h>
#include <algorithm>
#include <cctype>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <mutex>
#include <string>
#include <vector>
#if defined(__aarch64__) && defined(__linux__)
#include <sys/auxv.h>
#endif
using namespace godot;

// The Android build of ggml uses dot-product instructions (most phones since about 2018).
static bool cpu_supported() {
#if defined(__aarch64__) && defined(__linux__)
    constexpr unsigned long dot_product = 1UL << 20; // HWCAP_ASIMDDP
    return (getauxval(AT_HWCAP) & dot_product) != 0;
#else
    return true;
#endif
}

static double ms_since(std::chrono::steady_clock::time_point start) {
    return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
}

// One instance, one shared model and KV cache; callers serialize inference on a worker.
class KingdomLlama : public RefCounted {
    GDCLASS(KingdomLlama, RefCounted);
    llama_model *model = nullptr;
    llama_context *ctx = nullptr;
    std::mutex guard;
    static inline std::once_flag backend;
    std::vector<llama_token> cached; // Tokens currently held in the KV cache.
    Dictionary timing;

    // Next token among those the grammar allows, or -1 if there is none. Checking the whole vocabulary
    // is slow, so try the most likely tokens first and fall back to all of them.
    llama_token pick(llama_sampler *rules, llama_sampler *sampler, int n_vocab) {
        const float *logits = llama_get_logits_ith(ctx, -1);
        std::vector<llama_token_data> all(n_vocab);
        for (int i = 0; i < n_vocab; ++i) all[i] = {i, logits[i], 0.0f};
        const size_t likely = std::min<size_t>(256, all.size());
        std::partial_sort(all.begin(), all.begin() + likely, all.end(),
            [](const llama_token_data &a, const llama_token_data &b) { return a.logit > b.logit; });
        for (size_t size : {likely, all.size()}) {
            std::vector<llama_token_data> legal(all.begin(), all.begin() + size);
            llama_token_data_array data = {legal.data(), legal.size(), -1, false};
            llama_sampler_apply(rules, &data);
            legal.erase(std::remove_if(legal.begin(), legal.end(),
                [](const llama_token_data &t) { return std::isinf(t.logit); }), legal.end());
            if (legal.empty()) continue;
            data = {legal.data(), legal.size(), -1, false};
            llama_sampler_apply(sampler, &data);
            return data.selected < 0 ? -1 : data.data[data.selected].id;
        }
        return -1;
    }
    void close_model() {
        if (ctx) llama_free(ctx);
        if (model) llama_model_free(model);
        ctx = nullptr;
        model = nullptr;
        cached.clear();
    }
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("load_model", "path"), &KingdomLlama::load_model);
        ClassDB::bind_method(D_METHOD("parameter_count"), &KingdomLlama::parameter_count);
        ClassDB::bind_method(D_METHOD("generate", "prompt", "allowed"), &KingdomLlama::generate);
        ClassDB::bind_method(D_METHOD("is_supported"), &KingdomLlama::is_supported);
        ClassDB::bind_method(D_METHOD("last_timing"), &KingdomLlama::last_timing);
    }
    // At the word limit the grammar forbids a space, so the model would run words together.
    // True when the last word is finished, meaning the model wants anything but more letters.
    bool wants_to_end_word(const llama_vocab *vocab, int n_vocab) const {
        const float *logits = llama_get_logits_ith(ctx, -1);
        const auto best = static_cast<llama_token>(std::max_element(logits, logits + n_vocab) - logits);
        char piece[256];
        const int n = llama_token_to_piece(vocab, best, piece, sizeof(piece), 0, false);
        return n <= 0 || !(std::isalnum(static_cast<unsigned char>(piece[0])) || piece[0] == '\'');
    }
    // Ends a sentence that ran out of words, at its last comma if enough comes before it.
    static void finish_line(std::string &output, size_t begin) {
        const size_t comma = output.rfind(',');
        if (comma != std::string::npos && comma > begin &&
                std::count(output.begin() + begin, output.begin() + comma, ' ') >= 3) output.resize(comma);
        output += ".\"}";
    }
public:
    ~KingdomLlama() override { close_model(); }
    bool is_supported() const { return cpu_supported(); }
    // Milliseconds and token counts for the latest generate() call.
    Dictionary last_timing() {
        std::lock_guard<std::mutex> lock(guard);
        return timing.duplicate();
    }
    bool load_model(const String &path) {
        std::lock_guard<std::mutex> lock(guard);
        if (ctx) return true;
        if (!cpu_supported()) return false;
        std::call_once(backend, [] { llama_backend_init(); });
        auto mp = llama_model_default_params();
        mp.n_gpu_layers = 0;
        mp.use_mmap = true;
        model = llama_model_load_from_file(path.utf8().get_data(), mp);
        if (!model) return false;
        auto cp = llama_context_default_params();
        cp.n_ctx = 768;
        cp.n_batch = 512;
        cp.n_ubatch = 128;
        cp.n_threads = 2;
        cp.n_threads_batch = 2;
        ctx = llama_init_from_model(model, cp);
        if (!ctx) { close_model(); return false; }
        return true;
    }
    int64_t parameter_count() {
        std::lock_guard<std::mutex> lock(guard);
        return model ? static_cast<int64_t>(llama_model_n_params(model)) : 0;
    }
    String generate(const String &prompt, const PackedStringArray &allowed) {
        std::lock_guard<std::mutex> lock(guard);
        if (!ctx || allowed.is_empty()) return "";
        std::string alternatives;
        for (int i=0; i<allowed.size(); ++i) {
            std::string a = allowed[i].utf8().get_data();
            // The game decides which actions exist. Plain lowercase words cannot alter the grammar.
            if (a.empty() || a.size() > 16 || !std::all_of(a.begin(), a.end(), [](char c) { return c >= 'a' && c <= 'z'; })) return "";
            if (!alternatives.empty()) alternatives += " | ";
            alternatives += "\"" + a + "\"";
        }
        // The grammar is always derived from the simulation's legal actions.
        const std::string grammar =
            "root ::= \"{\\\"action\\\":\\\"\" action \"\\\",\\\"dialogue\\\":\\\"\" line \"\\\"}\"\n"
            "action ::= " + alternatives + "\n"
            "line ::= (word \",\"? \" \"){0,11} word [.!?]\n"
            "word ::= [a-zA-Z0-9']{1,16}\n";
        const auto *vocab = llama_model_get_vocab(model);
        const std::string input = prompt.utf8().get_data();
        int count = -llama_tokenize(vocab, input.data(), input.size(), nullptr, 0, false, true);
        if (count <= 0 || count > 512) return "";
        std::vector<llama_token> tokens(count);
        if (llama_tokenize(vocab, input.data(), input.size(), tokens.data(), count, false, true) != count) return "";
        // Keep the part of the previous prompt that is unchanged, normally the system instructions.
        size_t keep = 0;
        while (keep < cached.size() && keep + 1 < tokens.size() && cached[keep] == tokens[keep]) ++keep;
        if (!llama_memory_seq_rm(llama_get_memory(ctx), 0, static_cast<llama_pos>(keep), -1)) {
            llama_memory_clear(llama_get_memory(ctx), true);
            keep = 0;
        }
        cached.clear(); // Not trusted again until this prompt has been read.
        timing.clear();
        auto start = std::chrono::steady_clock::now();
        if (llama_decode(ctx, llama_batch_get_one(tokens.data() + keep, count - static_cast<int>(keep))) != 0) {
            llama_memory_clear(llama_get_memory(ctx), true);
            return "";
        }
        cached = tokens;
        timing["prompt_ms"] = ms_since(start);
        timing["prompt_tokens"] = count;
        timing["reused_tokens"] = static_cast<int>(keep);
        auto *rules = llama_sampler_init_grammar(vocab, grammar.c_str(), "root");
        if (!rules) return "";
        auto *sampler = llama_sampler_chain_init(llama_sampler_chain_default_params());
        if (!sampler) { llama_sampler_free(rules); return ""; }
        llama_sampler_chain_add(sampler, llama_sampler_init_top_k(20));
        llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.8f, 1));
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.7f));
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
        const int n_vocab = llama_vocab_n_tokens(vocab);
        double sample_ms = 0, decode_ms = 0;
        int generated = 0;
        std::string output;
        bool complete = false;
        const std::string opening = "\"dialogue\":\"";
        for (int step=0; step<112; ++step) {
            const size_t found = output.find(opening);
            if (found != std::string::npos) {
                const size_t begin = found + opening.size();
                if (std::count(output.begin() + begin, output.end(), ' ') >= 11 && std::isalnum(static_cast<unsigned char>(output.back())) &&
                        wants_to_end_word(vocab, n_vocab)) {
                    finish_line(output, begin);
                    complete = true;
                    break;
                }
            }
            start = std::chrono::steady_clock::now();
            llama_token tok = pick(rules, sampler, n_vocab);
            if (tok < 0 || llama_vocab_is_eog(vocab, tok)) break;
            llama_sampler_accept(rules, tok);
            sample_ms += ms_since(start);
            ++generated;
            char piece[256];
            int n = llama_token_to_piece(vocab, tok, piece, sizeof(piece), 0, false);
            if (n < 0 || n > static_cast<int>(sizeof(piece))) break;
            output.append(piece, n);
            if (!output.empty() && output.back() == '}') { complete = true; break; }
            start = std::chrono::steady_clock::now();
            if (llama_decode(ctx, llama_batch_get_one(&tok, 1)) != 0) break;
            cached.push_back(tok);
            decode_ms += ms_since(start);
        }
        llama_sampler_free(sampler);
        llama_sampler_free(rules);
        timing["sample_ms"] = sample_ms;
        timing["decode_ms"] = decode_ms;
        timing["generated_tokens"] = generated;
        return complete ? String::utf8(output.c_str()) : String();
    }
};

static void initialize(ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) ClassDB::register_class<KingdomLlama>();
}
static void terminate(ModuleInitializationLevel) {}

extern "C" {
GDExtensionBool GDE_EXPORT kingdom_llama_init(GDExtensionInterfaceGetProcAddress get_proc_address,
        const GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
    GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
    init.register_initializer(initialize);
    init.register_terminator(terminate);
    init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return init.init();
}
}

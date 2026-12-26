#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <llama.h>
#include <algorithm>
#include <array>
#include <cstdint>
#include <mutex>
#include <string>
#include <vector>
using namespace godot;

// One instance, one shared model and KV cache; callers serialize inference on a worker.
class KingdomLlama : public RefCounted {
    GDCLASS(KingdomLlama, RefCounted);
    llama_model *model = nullptr;
    llama_context *ctx = nullptr;
    std::mutex guard;
    static inline std::once_flag backend;
    void close_model() {
        if (ctx) llama_free(ctx);
        if (model) llama_model_free(model);
        ctx = nullptr;
        model = nullptr;
    }
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("load_model", "path"), &KingdomLlama::load_model);
        ClassDB::bind_method(D_METHOD("parameter_count"), &KingdomLlama::parameter_count);
        ClassDB::bind_method(D_METHOD("generate", "prompt", "allowed"), &KingdomLlama::generate);
    }
public:
    ~KingdomLlama() override { close_model(); }
    bool load_model(const String &path) {
        std::lock_guard<std::mutex> lock(guard);
        if (ctx) return true;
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
        const std::array<std::string, 7> legal = {"work","eat","rest","socialize","travel","shelter","trade"};
        std::string alternatives;
        for (int i=0; i<allowed.size(); ++i) {
            std::string a = allowed[i].utf8().get_data();
            if (std::find(legal.begin(), legal.end(), a) == legal.end()) return "";
            if (!alternatives.empty()) alternatives += " | ";
            alternatives += "\"" + a + "\"";
        }
        // The grammar is always derived from the simulation's legal actions.
        const std::string grammar =
            "root ::= \"{\\\"action\\\":\\\"\" action \"\\\",\\\"dialogue\\\":\\\"\" line \"\\\"}\"\n"
            "action ::= " + alternatives + "\n"
            "line ::= word (\" \" word){0,11} [.!?]\n"
            "word ::= [a-zA-Z0-9']{1,16} \",\"?\n";
        const auto *vocab = llama_model_get_vocab(model);
        const std::string input = prompt.utf8().get_data();
        int count = -llama_tokenize(vocab, input.data(), input.size(), nullptr, 0, false, true);
        if (count <= 0 || count > 512) return "";
        std::vector<llama_token> tokens(count);
        if (llama_tokenize(vocab, input.data(), input.size(), tokens.data(), count, false, true) != count) return "";
        llama_memory_clear(llama_get_memory(ctx), true);
        if (llama_decode(ctx, llama_batch_get_one(tokens.data(), count)) != 0) return "";
        auto *sampler = llama_sampler_chain_init(llama_sampler_chain_default_params());
        if (!sampler) return "";
        auto *rules = llama_sampler_init_grammar(vocab, grammar.c_str(), "root");
        if (!rules) { llama_sampler_free(sampler); return ""; }
        llama_sampler_chain_add(sampler, rules);
        llama_sampler_chain_add(sampler, llama_sampler_init_top_k(20));
        llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.8f, 1));
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.7f));
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
        std::string output;
        bool complete = false;
        for (int step=0; step<112; ++step) {
            llama_token tok = llama_sampler_sample(sampler, ctx, -1);
            if (llama_vocab_is_eog(vocab, tok)) break;
            char piece[256];
            int n = llama_token_to_piece(vocab, tok, piece, sizeof(piece), 0, false);
            if (n < 0 || n > static_cast<int>(sizeof(piece))) break;
            output.append(piece, n);
            if (!output.empty() && output.back() == '}') { complete = true; break; }
            if (llama_decode(ctx, llama_batch_get_one(&tok, 1)) != 0) break;
        }
        llama_sampler_free(sampler);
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

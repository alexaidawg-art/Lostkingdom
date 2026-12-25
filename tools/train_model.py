"""Reproducible tiny autoregressive neural language model for village decisions.
Synthetic training examples, not a general language model. No external weights.
"""
import base64
import json
from pathlib import Path
import numpy as np

ACTIONS = ["work", "eat", "rest", "socialize", "travel", "shelter", "trade"]
PHRASES = {
    "work": ["the village needs my hands .", "i have work before dusk .", "i can earn a little coin ."],
    "eat": ["i need a warm meal .", "my stomach is louder than the bells ."],
    "rest": ["i need some sleep .", "tomorrow can wait until dawn ."],
    "socialize": ["come share a story with me .", "have you heard the latest rumor ?"],
    "travel": ["i wonder what lies beyond the road .", "another village may need my help ."],
    "shelter": ["danger is close i must find shelter .", "the shadows are not safe ."],
    "trade": ["i should bring my goods to market .", "a fair trade keeps us alive ."],
}
rng = np.random.default_rng(181)
tokens = ["<bos>", "<eos>"] + ["@" + x for x in ACTIONS]
tokens += sorted(set(" ".join(sum(PHRASES.values(), [])).split()))
idx = {x: i for i, x in enumerate(tokens)}
v = len(tokens)
# Features: hungry,tired,night,danger,has_food,has_goods,has_coin,social,explore,far_from_home.
F = 10
H = 48
rows = []
labels = []
groups = []
for i in range(3600):
    c = rng.integers(0, 2, F).astype(np.float32)
    if c[3]: a = "shelter"
    elif c[0] and c[4]: a = "eat"
    elif c[1] or c[2]: a = "rest"
    elif c[0] and c[6]: a = "trade"
    elif c[5]: a = "trade"
    elif c[0] or not c[6]: a = "work"
    elif c[8] and not c[9]: a = "travel"
    elif c[7]: a = "socialize"
    else: a = "work"
    phrase = PHRASES[a][int(rng.integers(len(PHRASES[a])))]
    seq = ["<bos>", "<bos>", "@" + a] + phrase.split() + ["<eos>"]
    for k in range(2, len(seq)):
        x = np.zeros(F+2*v, dtype=np.float32)
        x[:F] = c
        x[F+idx[seq[k-2]]] = 1
        x[F+v+idx[seq[k-1]]] = 1
        rows.append(x); labels.append(idx[seq[k]]); groups.append(i)
X = np.array(rows); Y = np.array(labels); groups = np.array(groups)
train = np.flatnonzero(groups < 3200)
valid = np.flatnonzero(groups >= 3200)
W1 = rng.normal(0, .15, (F+2*v, H)).astype(np.float32)
B1 = np.zeros(H, np.float32)
W2 = rng.normal(0, .14, (H, v)).astype(np.float32)
B2 = np.zeros(v, np.float32)
params = [W1,B1,W2,B2]
m = [np.zeros_like(p) for p in params]; s = [np.zeros_like(p) for p in params]
t=0
for ep in range(32):
    for batch in np.array_split(rng.permutation(train), max(1,len(train)//192)):
        x=X[batch]; y=Y[batch]
        h=np.tanh(x@W1+B1); logits=h@W2+B2
        out=np.exp(logits-logits.max(axis=1,keepdims=True)); out/=out.sum(axis=1,keepdims=True)
        out[np.arange(len(y)),y]-=1; out/=len(y)
        g2=h.T@out; gb2=out.sum(axis=0)
        hidden=(out@W2.T)*(1-h*h)
        gs=[x.T@hidden,hidden.sum(axis=0),g2,gb2]
        t+=1
        for j,(p,g) in enumerate(zip(params,gs)):
            m[j]=.9*m[j]+.1*g; s[j]=.999*s[j]+.001*g*g
            p-=.004*(m[j]/(1-.9**t))/(np.sqrt(s[j]/(1-.999**t))+1e-8)
    if ep in (0,7,15,31):
        pred=(np.tanh(X[valid]@W1+B1)@W2+B2).argmax(1)
        print("epoch",ep+1,"held-out next-token accuracy",round(float((pred==Y[valid]).mean()),4))
def pack(a):
    scale=float(np.max(np.abs(a))/127) or 1
    return {"scale":scale,"data":base64.b64encode(np.round(a/scale).astype(np.int8).tobytes()).decode()}
def dequant(a):
    p=pack(a); return np.frombuffer(base64.b64decode(p["data"]),dtype=np.int8).reshape(a.shape)*p["scale"]
q1,qb1,q2,qb2=map(dequant,params)
action_rows=valid[np.array([Y[i] in [idx["@"+a] for a in ACTIONS] for i in valid])]
acc=float(((np.tanh(X[action_rows]@q1+qb1)@q2+qb2).argmax(1)==Y[action_rows]).mean())
report={"parameters":sum(p.size for p in params),"held_out_action_accuracy":acc,"training_contexts":3200,"held_out_contexts":400,"architecture":"conditional autoregressive two-token neural language model (tanh MLP, int8 weights)"}
data={"tokens":tokens,"features":F,"hidden":H,"w1":pack(W1),"b1":pack(B1),"w2":pack(W2),"b2":pack(B2),"report":report}
Path(__file__).resolve().parents[1].joinpath("models/village_mind.json").write_text(json.dumps(data,separators=(",",":"))+"\n")
print(report)

# Overview

`genex/torch` runs a small fully connected network in LibTorch. It takes
four `genex/tensor` values from Gene and keeps the parameters on one device
until close. The forward pass computes `relu(x W1 + b1) W2 + b2`. The output
contains raw scores. Use a trusted bridge built with `tools/build.gene`.

## One session, many batches

With the two packages imported under the aliases `torch` and `tensor`,
this example takes a scalar feature and produces two scores per row.

```gene
(import open ^from "." ^pkg "torch")
(import tensor ^from "." ^pkg "tensor")
(let session (open "./build/gene_torch.dylib"
  (tensor [1 1] [2]) (tensor [1] [1])
  (tensor [1 2] [1 -1]) (tensor [2] [0 1]) ^device "cpu"))
(try
  (let scores (session .predict (tensor [2 1] [-1 2])))
  scores/data/.to_list
  ensure session/.close)
# [0.0 1.0 5.0 -4.0]
```

Pass weights in the order `[inputs hidden]`, `[hidden]`,
`[hidden outputs]`, `[outputs]`. Prediction accepts `[rows inputs]`
and returns `[rows outputs]`. The model allows up to 65,536 parameters,
and each input, hidden and output batch allows up to 65,536 elements.
These caps bound the experimental adapter's temporary allocations.

## Execution and errors

The default device is `cpu`. Select `mps` for Apple GPU execution.
An unavailable device raises `InferenceError`. Loading failures, a closed
session and model or batch mismatches also raise `InferenceError`.
Invalid tensor storage raises `TensorError`.

Use one session serially. The call blocks its lane until the scores are
available. Close in `ensure`, even on failure. Close is idempotent.
There is no Python process in the inference path.

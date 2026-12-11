# Overview

`genex/tensor` is a small reference library in Gene. Add it to your package
under the alias `tensor`. The following batch has two rows with three features
each. A linear layer maps the features to two scores, then adds a bias to
each row and clamps negative scores to zero.

```gene
(import tensor matmul add relu sum ^from "." ^pkg "tensor")
(let x (tensor [2 3] [1 2 3  4 5 6]))
(let weights (tensor [3 2] [1 0  0 1  1 -1]))
(let bias (tensor [2] [-1 2]))
(let scores (x -> matmul weights -> add bias -> relu))
(let totals (sum scores 0))
[scores/shape scores/data/.to_list totals/data/.to_list]
# [#[2 2] [3.0 1.0 9.0 1.0] [12.0 2.0]]
```

## Shape rules

Storage is row-major. The last index varies fastest. A scalar has shape
`[]` and one element. Dimensions must be positive and a tensor holds at
most 1,048,576 elements. That limit also applies to broadcast results.
All operations allocate independent outputs. Treat the fields as read-only.
The shape list is frozen, but Gene allows field replacement and buffer
mutation. The operations recheck shape and storage length.

For `add`, `sub` and `mul`, align dimensions from the right. Each pair
must agree or include a singleton. Missing dimensions act like singletons.
For example, `[2 1 3]` and `[4 1]` produce `[2 4 3]`.

`slice` takes a zero-based axis and nonnegative start and stop offsets.
It copies the half-open interval. An axis of `-1` means the last dimension.
`sum` removes the selected axis. Omitting it returns a scalar tensor.

## Precision and failures

Inputs are converted to F32 storage. Matrix products and sums accumulate
in Gene floating-point arithmetic before rounding the output to F32.
Compare against other engines with a tolerance. Invalid dimensions,
incompatible shapes, bad slices and values outside the supported F32
range raise `TensorError`. Argument type mistakes follow Gene's normal
type checks.

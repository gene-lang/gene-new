# genex/tensor

An experimental numerical reference library written entirely in Gene. It uses
packed F32 buffers and ordinary Gene functions. No native dependency is needed.

From this directory, with the repository's `bin` directory on your path, run
`gene test`. To build the searchable reference, run `gene doc build .`.

The [overview](docs/book/overview.md) works through a dense layer and explains
shapes, broadcasting, slicing and precision. The [XOR example](../torch/examples/xor.gene)
trains both layers in Gene. The [implementation notes](../torch/RECOMMENDATIONS.md)
cover design tradeoffs and next steps.

This is a correctness reference for small inputs. Matrix multiplication uses a
triple loop. The storage limit does little to bound computation time for large
matrices. Prefer a native engine for substantial numerical workloads.

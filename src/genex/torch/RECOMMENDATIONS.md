# What the numerical pilot tells us about Gene

**Keep the current syntax and use packed buffers for native exchange.**
The same two-layer model now runs in ordinary Gene, in
LibTorch on CPU, and on an Apple GPU. This is enough evidence to recommend
Gene for small numerical prototypes and orchestration. Larger workloads
need separate measurements.

## What worked

The [training example](examples/xor.gene) starts from fixed weights and
uses full-batch gradient descent on all four XOR cases. It computes the
gradients of both weights and both biases explicitly. The gradient of ReLU
at zero is defined as zero in this example. After 100 steps, half the mean
squared error fell from 0.1283875 to 0.00004009. A threshold of 0.5 gave
the correct label for every case. The four training inputs are also the
entire truth table, so this checks numerical execution and learning, with
no claim about generalization.

| Inputs | Target | Gene | LibTorch CPU | LibTorch MPS |
| --- | ---: | ---: | ---: | ---: |
| 0, 0 | 0 | 0.01590717 | 0.01590717 | 0.01590717 |
| 0, 1 | 1 | 0.99507105 | 0.99507117 | 0.99507117 |
| 1, 0 | 1 | 0.99347115 | 0.99347115 | 0.99347115 |
| 1, 1 | 0 | 0.00087179 | 0.00087179 | 0.00087179 |

Tested with Gene 0.1.0 release, LibTorch 2.10.0 and 2.14.1 on an Apple M4 Pro.
The largest absolute difference was about 1.2e-7. The [tests](tests/inference_spec.gene)
allow 1e-4 and cover different batch sizes, output expansion, reuse,
weight ownership, bad shapes, missing symbols and closing twice. A separate
check compares all 17 parameter gradients with central differences at a
point away from the ReLU corner. This
comparison measures correctness. A four-row batch says little about speed.

## Language findings

- **Use ordinary functions and pipelines for layers.** A forward pass reads
  left to right. The line `(x -> matmul model/w1 -> add model/b1 -> relu)`
  names the operations in execution order. A named matrix function also
  distinguishes matrix products from elementwise multiplication. No new
  arithmetic operator or reader form was needed.
- **Keep shape checks in the library for now.** The annotation `(Buffer F32)`
  expresses storage. The relationship between a matrix and its bias depends
  on runtime dimensions. Test that relationship at construction and at
  execution. Frozen lists protect a shape's contents, but a record field
  can be replaced. The tests exercise that case. Revisit stronger invariants
  if real callers routinely construct inconsistent values.
- **Document the distinction between F32 storage and ordinary numbers.**
  The VM rejects `($buffer F32 [1 2])` because the elements are Int. The
  tensor constructor accepts integers and converts them deliberately.
  The library also translates F32 range failures to a typed TensorError.
  Add packed-buffer examples and error cases to the standard reference.
- **Keep device resources opaque.** The [session](src/torch.gene) captures
  an owned native pointer and the library in closures. It copies weights on
  open and releases the pointer before closing the library. The borrowed
  bytes of an FFI call must never be retained by an asynchronous operation.
  The current `$device/buffer` carries metadata only.

## Native exchange results

The [benchmarks](../../../benchmarks/README.md#native-buffer-exchange)
compare release builds of `a71b5d4c` and the buffer changes on the same
M4 Pro with Nim 2.4.2 and ORC. Each cell is the median of three runs,
each reporting the median of five warmed samples. All times are **µs per call**.

| Payload | Dynamic FFI before | After | Managed module before | After |
| --- | ---: | ---: | ---: | ---: |
| 4 KiB | 113 | 1.19 | 1.28 | 1.13 |
| 64 KiB | 1,875 | 5.37 | 7.08 | 3.54 |
| 1 MiB | 30,000 | 41.0 | 74.2 | 33.2 |

Both calls toggle one byte. The dynamic and compiled FFI paths now share
a temporary buffer and copy packed C byte elements in bulk. Boxed values
still take the checked path. A managed module copies from immutable Bytes
into its own memory during a borrow and returns new Bytes. A size query
or short read no longer allocates a full intermediate copy.

The [LibTorch adapter](src/torch.gene) and [SDL adapter](../sdl2/src/buffers.gene)
use [little-endian bulk conversions](../../../docs/book/native.md#exchanging-numeric-buffers)
in place of lists of scalars and byte fragments. For a two-layer CPU
identity model, the timed call includes Gene input conversion, native
prediction and Gene output conversion.

| F32 rows | Before (µs) | After (µs) |
| ---: | ---: | ---: |
| 1,024 | 750 | 14.2 |
| 16,384 | 11,500 | 109 |
| 65,536 | 45,000 | 438 |

This model deliberately does very little arithmetic. These timings isolate
the benefit for a transfer-heavy workload. They do not predict GPU speed
or the improvement for a large model.

## Priorities

1. **Keep call-scoped copies as the default.** The remaining temporary
   buffers preserve ownership and write-back semantics. Profile a real
   workload before introducing shared storage. A borrowed pointer would
   need an explicit lifetime, mutation and aliasing rules, and a way to
   keep asynchronous device operations from outliving their inputs.
2. **Qualify a useful workload.** Run a small real embedding or reranking
   model on representative batches. Record warm and cold latency, peak
   memory, throughput, packing, device execution and readback. Compare a
   persistent model server and the in-process path against the same Python
   baseline. For an exported graph, consider an optional ONNX Runtime
   package. This prototype only supports the two-layer topology.
3. **Move blocking work off the caller's lane before serving concurrent
   traffic.** Use a bounded worker, keep storage alive until device completion,
   and return a Gene task. Exercise cancellation during submission, shutdown
   with work in flight, error propagation and repeated lifecycle tests.
4. **Add CUDA on an NVIDIA test host.** Build against a CUDA-enabled engine,
   verify actual GPU placement and compare scores with CPU. Test unavailable
   devices, out-of-memory handling and incompatible installations. The current
   tool builds a macOS dylib for CPU and MPS. CUDA, a Linux build and custom
   Gene-authored GPU kernels remain future work.

Keep experimental tensor and backend code under `genex/`. The transferable
parts are buffer handling, native diagnostics and resource lifetime rules.
If a future experiment needs new syntax or language semantics, bring the
smallest failing example to the owner before implementing that change.

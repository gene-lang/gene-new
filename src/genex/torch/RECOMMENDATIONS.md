# What the numerical pilot tells us about Gene

**Keep the current syntax. Improve how numerical data crosses the native
boundary first.** The same two-layer model now runs in ordinary Gene, in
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

## Priorities

1. **Measure and remove redundant copies.** The [Gene adapter](src/torch.gene)
   builds a list of four-byte chunks, concatenates it, converts it to a
   list of bytes and constructs a C byte buffer. The [VM](../../gene/vm.nim#L30897)
   copies that buffer in and back out. The C++ shim needs its own storage
   for persistent tensors. This is also visible in the [SDL adapter](../sdl2/src/buffers.gene).
   First benchmark the native module API's bulk byte copies against this
   path at 4 KiB, 64 KiB and 1 MiB. The earlier one-byte mutation probe
   cost about 45.5 ms per 1 MiB dynamic call, excluding Gene packing.
   Add shared bulk conversion helpers under `gene/` if both adapters benefit.
   Test byte order, empty buffers, range checks, aliasing and mutation.
   Specify ownership and lifetime before exposing any borrowed packed memory.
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

# genex/torch

Experimental inference for a dense layer, ReLU and a second dense layer.
[Train XOR](examples/xor.gene) with the pure Gene [tensor library](../tensor/README.md),
then [compare predictions](examples/native.gene) with LibTorch using the same
weights. The package accepts parameters directly and has no checkpoint loader.

## Run the example

From the repository root, with a release build of Gene, run the commands below.
Training and its two tests work without native libraries.

```sh
export PATH="$PWD/bin:$PATH"
cd src/genex/torch
gene run examples/xor.gene
gene test --name "Gene training"
```

The checked-in lock uses the sibling tensor package. Run `gene pkg resolve`
if you change a manifest. If the default package store is read-only, set
`GENE_USER_PACKAGES` to an absolute writable directory.

## Build and test native inference on Apple silicon

Use a C++20 compiler and a matching macOS SDK. Set `LIBTORCH` to an absolute
directory containing `include/ATen` and `lib/libtorch.dylib`. The build
defaults to `/opt/homebrew/opt/pytorch`. A compatible arm64 PyTorch wheel's
unpacked `torch` directory also works. Its C++ libraries run directly from
Gene. No Python interpreter is used for inference.

```sh
gene run tools/build.gene
gene test
gene run examples/native.gene cpu
GENE_TEST_DEVICE=mps gene test
gene run examples/native.gene mps
```

The build accepts a prefix as its first argument and respects `CXX` and
`SDKROOT`. It loads the candidate before replacing the local bridge. If that
load fails, check library dependencies and architecture. An MPS run needs
a process with GPU access. It fails explicitly when the device is unavailable.

## Reproducible dependency setup

If Homebrew's LibTorch has missing dependencies, the following alternative
worked on the test Mac. Run from the repository root with an arm64 Python
3.12 environment available. This installs a wheel in an isolated directory
for its headers and libraries. Keep that directory until you rebuild against
another LibTorch. The bridge uses the library path at runtime.

```sh
uv pip install --no-deps --only-binary :all: --python 3.12 --target tmp/astra63-libtorch torch==2.10.0
export LIBTORCH="$PWD/tmp/astra63-libtorch/torch"
```

Then run the build from `src/genex/torch` as above. On the test machine
the default SDK was too new for the linker, so the build used
`SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`.

Read the [session API](docs/book/overview.md) for shapes, limits, errors and
cleanup. See [recommendations](RECOMMENDATIONS.md) for the tested results
and priorities before adding more backends.

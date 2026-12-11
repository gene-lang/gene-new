// Private ABI v1. All frames contain little-endian u32 and F32 words.
// No pointer into the caller's temporary byte buffer survives a call.
#include <ATen/ATen.h>
#include <c10/core/InferenceMode.h>
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <new>

#define GENE_EXPORT extern "C" __attribute__((visibility("default")))
static_assert(sizeof(float) == 4 && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__);

namespace {
constexpr int64_t limit = 65536;
struct Session {
    at::Tensor w1, b1, w2, b2;
    char error[512]{};

    int fail(const char *message) noexcept {
        std::snprintf(error, sizeof(error), "%s", message);
        return -1;
    }
};

uint32_t word(const uint8_t *p) {
    uint32_t value;
    std::memcpy(&value, p, sizeof(value));
    return value;
}

at::Tensor read_tensor(const uint8_t *&p, at::IntArrayRef shape, at::Device device) {
    auto t = at::empty(shape, at::TensorOptions().dtype(at::kFloat).device(at::kCPU));
    std::memcpy(t.data_ptr<float>(), p, t.nbytes());
    p += t.nbytes();
    return t.to(device);
}

template<class F>
int guarded(Session *s, F body) noexcept {
    if (!s) return -1;
    try {
        c10::InferenceMode guard;
        return body();
    } catch (const std::exception &e) {
        return s->fail(e.what());
    } catch (...) {
        return s->fail("unknown LibTorch failure");
    }
}
}

GENE_EXPORT Session *gene_mlp_v1_create() noexcept {
    return new (std::nothrow) Session();
}

GENE_EXPORT void gene_mlp_v1_release(Session *s) noexcept { delete s; }
GENE_EXPORT const char *gene_mlp_v1_error(Session *s) noexcept { return s->error; }

GENE_EXPORT int gene_mlp_v1_load(Session *s, const uint8_t *p, size_t bytes) noexcept {
    return guarded(s, [&] {
        if (s->w1.defined() || !p || bytes < 16) return s->fail("invalid model frame");
        const auto backend = word(p);
        const int64_t in = word(p+4), hidden = word(p+8), out = word(p+12);
        if (!in || !hidden || !out || in > limit || hidden > limit || out > limit)
            return s->fail("invalid layer dimensions");
        const int64_t count = in * hidden + hidden + hidden * out + out;
        if (count > limit || bytes != 16 + sizeof(float) * count)
            return s->fail("invalid weight count");
        if (backend > 1 || (backend == 1 && !at::hasMPS()))
            return s->fail("MPS device unavailable");
        const at::Device device(backend == 1 ? at::kMPS : at::kCPU);
        p += 16;
        s->w1 = read_tensor(p, {in, hidden}, device);
        s->b1 = read_tensor(p, {hidden}, device);
        s->w2 = read_tensor(p, {hidden, out}, device);
        s->b2 = read_tensor(p, {out}, device);
        return 0;
    });
}

GENE_EXPORT int gene_mlp_v1_predict(Session *s, uint8_t *frame, size_t bytes) noexcept {
    return guarded(s, [&] {
        if (!frame || bytes < 4 || !s->b2.defined()) return s->fail("invalid batch frame");
        const int64_t rows = word(frame);
        const auto in = s->w1.size(0), hidden = s->w1.size(1), out = s->w2.size(1);
        const auto capacity = rows * std::max(in, out);
        if (!rows || capacity > limit || rows * hidden > limit ||
            bytes != 4 + sizeof(float) * capacity) return s->fail("invalid batch dimensions");
        const uint8_t *p = frame + 4;
        auto x = read_tensor(p, {rows, in}, s->w1.device());
        auto h = at::relu(at::add(at::mm(x, s->w1), s->b1));
        auto y = at::add(at::mm(h, s->w2), s->b2).cpu().contiguous();
        std::memcpy(frame + 4, y.data_ptr<float>(), y.nbytes());
        return 0;
    });
}

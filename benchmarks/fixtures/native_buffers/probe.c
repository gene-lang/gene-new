#include "native_api.h"
#include <stdlib.h>

int touch(uint8_t *p, size_t n) {
    if (n) p[0] ^= 1;
    return 0;
}
static uint32_t roundtrip(const GeneApi *api, void *user, const GeneHandle *args,
    size_t count, const GeneNamedArg *named, size_t names, GeneHandle env,
    GeneHandle *result, GeneHandle *error, GeneOutBytes *diag) {
    if (count != 1 || names) return GENE_API_ERROR;
    GeneOutBytes buf = {user, 1048576, 0};
    uint32_t status = api->copy_bytes(api->runtime_context, args[0], &buf, diag);
    if (status != GENE_API_OK || buf.required > buf.capacity) return GENE_API_ERROR;
    touch(buf.data, buf.required);
    return api->new_bytes(api->runtime_context, buf.data, buf.required, result, diag);
}
uint32_t gene_module_init(const GeneApi *api, GeneHandle env, GeneOutBytes *diag) {
    if (api->version != GENE_API_VERSION || api->struct_size < sizeof(GeneApi))
        return GENE_API_ERROR;
    void *scratch = malloc(1048576);
    if (!scratch) return GENE_API_ERROR;
    GeneHandle fn = 0;
    GeneRegistration token = 0;
    uint32_t status = api->register_callback(api->runtime_context, env,
        (const uint8_t*)"roundtrip", 9, roundtrip, scratch, free, &fn, &token, diag);
    if (status != GENE_API_OK) { free(scratch); return status; }
    return api->release(api->runtime_context, fn, diag);
}

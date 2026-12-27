// Pulse macOS Metal GPU rasterizer. Context setup follows Impeller
// impeller/renderer/backend/metal/context_mtl.mm (MTLCreateSystemDefaultDevice).
// Solid fills follow impeller/entity/contents/solid_color_contents.cc.
// Linear gradient t follows impeller/entity/shaders/gradients/linear_gradient_fill.frag.
// Flutter Authors, BSD-3-Clause.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

typedef struct {
    uint32_t width;
    uint32_t height;
    float left, top, right, bottom;
    float cr, cg, cb, ca;
    float clip_l, clip_t, clip_r, clip_b;
    float stroke;
    float stroke_width;
    float is_rrect;
    float radii[8];
    float clip_count;
} PulseFillUniforms;

typedef struct {
    uint32_t width;
    uint32_t height;
    float left, top, right, bottom;
    float start_x, start_y, end_x, end_y;
    float tile_mode;
    float color_count;
    float clip_l, clip_t, clip_r, clip_b;
    float clip_count;
    float radial;
    float radius;
} PulseGradientUniforms;

typedef struct {
    uint32_t width;
    uint32_t height;
    float cr, cg, cb, ca;
} PulseShadowUniforms;

static id<MTLDevice> g_device;
static id<MTLCommandQueue> g_queue;
static id<MTLComputePipelineState> g_fill;
static id<MTLComputePipelineState> g_gradient;
static id<MTLComputePipelineState> g_shadow;
static uint64_t g_shader_runs;
static char g_device_name[128];
static int g_ready;

// All Pulse state above is process-global and unsynchronized by design: every
// entry point commits and blocks on its command buffer (`waitUntilCompleted`),
// so the single-threaded test/replay path never overlaps kernel dispatches.

static NSString *const kPulseMetalSource = @
"#include <metal_stdlib>\n"
"using namespace metal;\n"
"struct FillU {\n"
"  uint width; uint height;\n"
"  float left, top, right, bottom;\n"
"  float cr, cg, cb, ca;\n"
"  float clip_l, clip_t, clip_r, clip_b;\n"
"  float stroke; float stroke_width; float is_rrect;\n"
"  float radii[8];\n"
"  float clip_count;\n"
"};\n"
"struct GradU {\n"
"  uint width; uint height;\n"
"  float left, top, right, bottom;\n"
"  float start_x, start_y, end_x, end_y;\n"
"  float tile_mode; float color_count;\n"
"  float clip_l, clip_t, clip_r, clip_b;\n"
"  float clip_count; float radial; float radius;\n"
"};\n"
"struct ShadowU {\n"
"  uint width; uint height;\n"
"  float cr, cg, cb, ca;\n"
"};\n"
"static float scale_min(float minv, float r1, float r2, float limit) {\n"
"  float sum = r1 + r2;\n"
"  if (sum > limit && sum != 0.0) return min(minv, limit / sum);\n"
"  return minv;\n"
"}\n"
"static bool rrect_contains(float l, float t, float r, float b, thread float *radii, float px, float py) {\n"
"  if (px < l || px >= r || py < t || py >= b) return false;\n"
"  float w = r - l; float h = b - t;\n"
"  float scale = 1.0;\n"
"  scale = scale_min(scale, radii[7], radii[1], h);\n"
"  scale = scale_min(scale, radii[0], radii[2], w);\n"
"  scale = scale_min(scale, radii[3], radii[5], h);\n"
"  scale = scale_min(scale, radii[4], radii[6], w);\n"
"  float tlx = radii[0] * scale, tly = radii[1] * scale;\n"
"  float trx = radii[2] * scale, tryv = radii[3] * scale;\n"
"  float brx = radii[4] * scale, bry = radii[5] * scale;\n"
"  float blx = radii[6] * scale, bly = radii[7] * scale;\n"
"  float x = 0.0, y = 0.0, rx = 0.0, ry = 0.0;\n"
"  if (px < l + tlx && py < t + tly) { x = px - l - tlx; y = py - t - tly; rx = tlx; ry = tly; }\n"
"  else if (px > r - trx && py < t + tryv) { x = px - r + trx; y = py - t - tryv; rx = trx; ry = tryv; }\n"
"  else if (px > r - brx && py > b - bry) { x = px - r + brx; y = py - b + bry; rx = brx; ry = bry; }\n"
"  else if (px < l + blx && py > b - bly) { x = px - l - blx; y = py - b + bly; rx = blx; ry = bly; }\n"
"  else return true;\n"
"  if (rx <= 0.0 || ry <= 0.0) return false;\n"
"  x = x / rx; y = y / ry;\n"
"  return !(x * x + y * y > 1.0);\n"
"}\n"
"static bool square_contains(float l, float t, float r, float b, float px, float py) {\n"
"  return px >= l && px < r && py >= t && py < b;\n"
"}\n"
"static uchar channel(uchar src, uchar dst, uint a, uint b) {\n"
"  return (uchar)((src * a + dst * b + (a + b) / 2) / (a + b));\n"
"}\n"
"static void blend(device uchar *px, uchar sr, uchar sg, uchar sb, uchar sa) {\n"
"  if (sa == 0) return;\n"
"  if (sa == 255) { px[0]=sr; px[1]=sg; px[2]=sb; px[3]=sa; return; }\n"
"  uchar dr=px[0], dg=px[1], db=px[2], da=px[3];\n"
"  uint a = (uint)sa * 255;\n"
"  uint b = (uint)da * (255 - (uint)sa);\n"
"  px[3] = (uchar)((a + b + 127) / 255);\n"
"  px[0] = channel(sr, dr, a, b);\n"
"  px[1] = channel(sg, dg, a, b);\n"
"  px[2] = channel(sb, db, a, b);\n"
"}\n"
"static bool clips_ok(float px, float py, float clip_l, float clip_t, float clip_r, float clip_b, float clip_count, constant float *clips) {\n"
"  if (!(px >= clip_l && px < clip_r && py >= clip_t && py < clip_b)) return false;\n"
"  int n = (int)clip_count;\n"
"  for (int i = 0; i < n; i++) {\n"
"    float rr[8];\n"
"    for (int k = 0; k < 8; k++) rr[k] = clips[i*12+4+k];\n"
"    if (!rrect_contains(clips[i*12+0], clips[i*12+1], clips[i*12+2], clips[i*12+3], rr, px, py)) return false;\n"
"  }\n"
"  return true;\n"
"}\n"
"kernel void pulse_fill(device uchar *pixels [[buffer(0)]],\n"
"                       constant FillU &u [[buffer(1)]],\n"
"                       constant float *clips [[buffer(2)]],\n"
"                       uint2 gid [[thread_position_in_grid]]) {\n"
"  if (gid.x >= u.width || gid.y >= u.height) return;\n"
"  float px = (float)gid.x + 0.5; float py = (float)gid.y + 0.5;\n"
"  if (!clips_ok(px, py, u.clip_l, u.clip_t, u.clip_r, u.clip_b, u.clip_count, clips)) return;\n"
"  float radii[8]; for (int i=0;i<8;i++) radii[i]=u.radii[i];\n"
"  bool inside = false;\n"
"  if (u.stroke > 0.5) {\n"
"    float stroke_half = u.stroke_width == 0.0 ? 0.5 : u.stroke_width / 2.0;\n"
"    float ol = u.left - stroke_half, ot = u.top - stroke_half, orr = u.right + stroke_half, ob = u.bottom + stroke_half;\n"
"    float outer_r[8]; float inner_r[8];\n"
"    for (int i=0;i<8;i++) { outer_r[i] = max(0.0, radii[i] + stroke_half); inner_r[i] = max(0.0, radii[i] - stroke_half); }\n"
"    bool in_outer = u.is_rrect > 0.5 ? rrect_contains(ol, ot, orr, ob, outer_r, px, py) : square_contains(ol, ot, orr, ob, px, py);\n"
"    float il = u.left + stroke_half, it = u.top + stroke_half, ir = u.right - stroke_half, ib = u.bottom - stroke_half;\n"
"    bool in_inner = (ir > il && ib > it) && (u.is_rrect > 0.5 ? rrect_contains(il, it, ir, ib, inner_r, px, py) : square_contains(il, it, ir, ib, px, py));\n"
"    inside = in_outer && !in_inner;\n"
"  } else {\n"
"    inside = u.is_rrect > 0.5 ? rrect_contains(u.left, u.top, u.right, u.bottom, radii, px, py) : square_contains(u.left, u.top, u.right, u.bottom, px, py);\n"
"  }\n"
"  if (!inside) return;\n"
"  device uchar *p = pixels + ((gid.y * u.width + gid.x) * 4);\n"
"  blend(p, (uchar)u.cr, (uchar)u.cg, (uchar)u.cb, (uchar)u.ca);\n"
"}\n"
"static float tile_t(float t, float mode, thread bool *ok) {\n"
"  *ok = true;\n"
"  if (mode < 0.5) { if (t < 0.0) return 0.0; if (t > 1.0) return 1.0; return t; }\n"
"  if (mode < 1.5) { return t - floor(t); }\n"
"  if (mode < 2.5) { float u = t - floor(t / 2.0) * 2.0; return u > 1.0 ? 2.0 - u : u; }\n"
"  if (t < 0.0 || t > 1.0) { *ok = false; return 0.0; }\n"
"  return t;\n"
"}\n"
"static uchar qchan(float x) {\n"
"  float v = round(x * 255.0);\n"
"  if (v <= 0.0) return 0; if (v >= 255.0) return 255; return (uchar)v;\n"
"}\n"
"static void lerp_color(constant float *cols, constant float *stops, int n, float t,\n"
"                       thread uchar *r, thread uchar *g, thread uchar *b, thread uchar *a) {\n"
"  if (n <= 0) { *r=*g=*b=*a=0; return; }\n"
"  if (n == 1 || t <= stops[0]) { *a=(uchar)cols[0]; *r=(uchar)cols[1]; *g=(uchar)cols[2]; *b=(uchar)cols[3]; return; }\n"
"  if (t >= stops[n-1]) { int i=n-1; *a=(uchar)cols[i*4]; *r=(uchar)cols[i*4+1]; *g=(uchar)cols[i*4+2]; *b=(uchar)cols[i*4+3]; return; }\n"
"  int i = n - 1;\n"
"  while (i > 0 && stops[i] > t) i--;\n"
"  float span = stops[i+1]-stops[i];\n"
"  float local = span == 0.0 ? 0.0 : (t-stops[i])/span;\n"
"  float a0=cols[i*4]/255.0, r0=cols[i*4+1]/255.0, g0=cols[i*4+2]/255.0, b0=cols[i*4+3]/255.0;\n"
"  float a1=cols[(i+1)*4]/255.0, r1=cols[(i+1)*4+1]/255.0, g1=cols[(i+1)*4+2]/255.0, b1=cols[(i+1)*4+3]/255.0;\n"
"  *a = qchan(clamp(a0*(1.0-local)+a1*local, 0.0, 1.0));\n"
"  *r = qchan(clamp(r0*(1.0-local)+r1*local, 0.0, 1.0));\n"
"  *g = qchan(clamp(g0*(1.0-local)+g1*local, 0.0, 1.0));\n"
"  *b = qchan(clamp(b0*(1.0-local)+b1*local, 0.0, 1.0));\n"
"}\n"
"kernel void pulse_gradient(device uchar *pixels [[buffer(0)]],\n"
"                           constant GradU &u [[buffer(1)]],\n"
"                           constant float *stops [[buffer(2)]],\n"
"                           constant float *cols [[buffer(3)]],\n"
"                           constant float *clips [[buffer(4)]],\n"
"                           uint2 gid [[thread_position_in_grid]]) {\n"
"  if (gid.x >= u.width || gid.y >= u.height) return;\n"
"  float px = (float)gid.x + 0.5; float py = (float)gid.y + 0.5;\n"
"  if (!clips_ok(px, py, u.clip_l, u.clip_t, u.clip_r, u.clip_b, u.clip_count, clips)) return;\n"
"  if (!(px >= u.left && px < u.right && py >= u.top && py < u.bottom)) return;\n"
"  float t;\n"
"  if (u.radial > 0.5) {\n"
"    float dx = px - u.start_x; float dy = py - u.start_y;\n"
"    float d = sqrt(dx*dx+dy*dy);\n"
"    t = u.radius == 0.0 ? 0.0 : d / u.radius;\n"
"  } else {\n"
"    float dx = u.end_x - u.start_x; float dy = u.end_y - u.start_y;\n"
"    float denom = dx*dx+dy*dy;\n"
"    t = denom == 0.0 ? 0.0 : ((px-u.start_x)*dx + (py-u.start_y)*dy) / denom;\n"
"  }\n"
"  bool ok; float u_t = tile_t(t, u.tile_mode, &ok);\n"
"  if (!ok) return;\n"
"  uchar r,g,b,a; lerp_color(cols, stops, (int)u.color_count, u_t, &r, &g, &b, &a);\n"
"  device uchar *p = pixels + ((gid.y * u.width + gid.x) * 4);\n"
"  blend(p, r, g, b, a);\n"
"}\n"
"kernel void pulse_shadow(device uchar *pixels [[buffer(0)]],\n"
"                         constant uchar *alphas [[buffer(1)]],\n"
"                         constant ShadowU &u [[buffer(2)]],\n"
"                         uint2 gid [[thread_position_in_grid]]) {\n"
"  if (gid.x >= u.width || gid.y >= u.height) return;\n"
"  uint idx = gid.y * u.width + gid.x;\n"
"  uchar a = alphas[idx];\n"
"  if (a == 0) return;\n"
"  device uchar *p = pixels + (idx * 4);\n"
"  blend(p, (uchar)u.cr, (uchar)u.cg, (uchar)u.cb, a);\n"
"}\n";

static int pulse_metal_init(void) {
    if (g_ready) return 1;
    @autoreleasepool {
        g_device = MTLCreateSystemDefaultDevice();
        if (!g_device) return 0;
        const char *name = [[g_device name] UTF8String];
        if (name) strncpy(g_device_name, name, sizeof(g_device_name) - 1);
        g_queue = [g_device newCommandQueue];
        NSError *err = nil;
        id<MTLLibrary> lib = [g_device newLibraryWithSource:kPulseMetalSource options:nil error:&err];
        if (!lib) return 0;
        id<MTLFunction> fill_fn = [lib newFunctionWithName:@"pulse_fill"];
        id<MTLFunction> grad_fn = [lib newFunctionWithName:@"pulse_gradient"];
        id<MTLFunction> sh_fn = [lib newFunctionWithName:@"pulse_shadow"];
        if (!fill_fn || !grad_fn || !sh_fn) return 0;
        g_fill = [g_device newComputePipelineStateWithFunction:fill_fn error:&err];
        g_gradient = [g_device newComputePipelineStateWithFunction:grad_fn error:&err];
        g_shadow = [g_device newComputePipelineStateWithFunction:sh_fn error:&err];
        if (!g_fill || !g_gradient || !g_shadow) return 0;
        g_ready = 1;
        return 1;
    }
}

int32_t pulse_metal_is_available(void) {
    return pulse_metal_init();
}

int32_t pulse_metal_device_name(uint8_t *out, size_t out_len) {
    if (!pulse_metal_init() || !out) return -1;
    size_t n = strlen(g_device_name);
    if (n > out_len) n = out_len;
    memcpy(out, g_device_name, n);
    return (int32_t)strlen(g_device_name);
}

uint64_t pulse_metal_shader_runs(void) {
    return g_shader_runs;
}

static void dispatch2d(id<MTLComputePipelineState> pipe, id<MTLComputeCommandEncoder> enc, uint32_t w, uint32_t h) {
    (void)pipe;
    MTLSize tg = MTLSizeMake(8, 8, 1);
    MTLSize groups = MTLSizeMake((w + 7) / 8, (h + 7) / 8, 1);
    [enc dispatchThreadgroups:groups threadsPerThreadgroup:tg];
}

static int submit(void (^encode)(id<MTLComputeCommandEncoder>)) {
    if (!pulse_metal_init()) return -3;
    @autoreleasepool {
        id<MTLCommandBuffer> cmd = [g_queue commandBuffer];
        id<MTLComputeCommandEncoder> enc = [cmd computeCommandEncoder];
        encode(enc);
        [enc endEncoding];
        [cmd commit];
        [cmd waitUntilCompleted];
        if (cmd.status == MTLCommandBufferStatusError) return -2;
        g_shader_runs += 1;
        return 0;
    }
}

int32_t pulse_metal_fill(uint8_t *pixels, size_t pixels_len, uint32_t width, uint32_t height,
                         double left, double top, double right, double bottom,
                         uint8_t cr, uint8_t cg, uint8_t cb, uint8_t ca,
                         double clip_l, double clip_t, double clip_r, double clip_b,
                         int32_t stroke, double stroke_width, int32_t is_rrect,
                         const double *radii, size_t radii_len,
                         const double *clips, size_t clips_len) {
    if (!pixels || pixels_len < (size_t)width * (size_t)height * 4) return -1;
    if (!pulse_metal_init()) return -3;
    PulseFillUniforms u;
    memset(&u, 0, sizeof(u));
    u.width = width; u.height = height;
    u.left = (float)left; u.top = (float)top; u.right = (float)right; u.bottom = (float)bottom;
    u.cr = cr; u.cg = cg; u.cb = cb; u.ca = ca;
    u.clip_l = (float)clip_l; u.clip_t = (float)clip_t; u.clip_r = (float)clip_r; u.clip_b = (float)clip_b;
    u.stroke = stroke ? 1.f : 0.f;
    u.stroke_width = (float)stroke_width;
    u.is_rrect = is_rrect ? 1.f : 0.f;
    if (radii && radii_len >= 8) {
        for (int i = 0; i < 8; i++) u.radii[i] = (float)radii[i];
    }
    uint32_t clip_count = (uint32_t)(clips_len / 12);
    u.clip_count = (float)clip_count;
    // Upload a clip buffer sized to the real clip count so every rounded clip is
    // applied (software has no limit; the GPU previously truncated at 8).
    size_t clip_floats = (size_t)clip_count * 12;
    if (clip_floats == 0) clip_floats = 1;
    float *clip_f = (float *)calloc(clip_floats, sizeof(float));
    if (!clip_f) return -1;
    if (clips && clip_count > 0) {
        for (uint32_t i = 0; i < clip_count * 12; i++) clip_f[i] = (float)clips[i];
    }
    size_t clip_bytes = clip_floats * sizeof(float);
    __block int rc = 0;
    @autoreleasepool {
        id<MTLBuffer> pix = [g_device newBufferWithBytes:pixels length:pixels_len options:MTLResourceStorageModeShared];
        id<MTLBuffer> uni = [g_device newBufferWithBytes:&u length:sizeof(u) options:MTLResourceStorageModeShared];
        id<MTLBuffer> cl = [g_device newBufferWithBytes:clip_f length:clip_bytes options:MTLResourceStorageModeShared];
        rc = submit(^(id<MTLComputeCommandEncoder> enc) {
            [enc setComputePipelineState:g_fill];
            [enc setBuffer:pix offset:0 atIndex:0];
            [enc setBuffer:uni offset:0 atIndex:1];
            [enc setBuffer:cl offset:0 atIndex:2];
            dispatch2d(g_fill, enc, width, height);
        });
        if (rc == 0) memcpy(pixels, pix.contents, pixels_len);
    }
    free(clip_f);
    return rc;
}

int32_t pulse_metal_gradient(uint8_t *pixels, size_t pixels_len, uint32_t width, uint32_t height,
                             double left, double top, double right, double bottom,
                             double start_x, double start_y, double end_x, double end_y,
                             int32_t tile_mode, int32_t radial, double radius,
                             const double *stops, size_t stops_len,
                             const uint8_t *colors, size_t colors_len,
                             double clip_l, double clip_t, double clip_r, double clip_b,
                             const double *clips, size_t clips_len) {
    if (!pixels || pixels_len < (size_t)width * (size_t)height * 4) return -1;
    if (!pulse_metal_init()) return -3;
    uint32_t n = (uint32_t)stops_len;
    if (n == 0 || colors_len < n * 4) return -1;
    PulseGradientUniforms u;
    memset(&u, 0, sizeof(u));
    u.width = width; u.height = height;
    u.left = (float)left; u.top = (float)top; u.right = (float)right; u.bottom = (float)bottom;
    u.start_x = (float)start_x; u.start_y = (float)start_y;
    u.end_x = (float)end_x; u.end_y = (float)end_y;
    u.tile_mode = (float)tile_mode;
    u.color_count = (float)n;
    u.clip_l = (float)clip_l; u.clip_t = (float)clip_t; u.clip_r = (float)clip_r; u.clip_b = (float)clip_b;
    u.radial = radial ? 1.f : 0.f;
    u.radius = (float)radius;
    uint32_t clip_count = (uint32_t)(clips_len / 12);
    u.clip_count = (float)clip_count;
    // Upload a clip buffer sized to the real clip count so every rounded clip is
    // applied (software has no limit; the GPU previously truncated at 8).
    size_t clip_floats = (size_t)clip_count * 12;
    if (clip_floats == 0) clip_floats = 1;
    float *stop_f = (float *)calloc(n, sizeof(float));
    float *col_f = (float *)calloc(n * 4, sizeof(float));
    float *clip_f = (float *)calloc(clip_floats, sizeof(float));
    if (!stop_f || !col_f || !clip_f) { free(stop_f); free(col_f); free(clip_f); return -1; }
    for (uint32_t i = 0; i < n; i++) stop_f[i] = (float)stops[i];
    for (uint32_t i = 0; i < n * 4; i++) col_f[i] = (float)colors[i];
    if (clips && clip_count > 0) {
        for (uint32_t i = 0; i < clip_count * 12; i++) clip_f[i] = (float)clips[i];
    }
    size_t clip_bytes = clip_floats * sizeof(float);
    __block int rc = 0;
    @autoreleasepool {
        id<MTLBuffer> pix = [g_device newBufferWithBytes:pixels length:pixels_len options:MTLResourceStorageModeShared];
        id<MTLBuffer> uni = [g_device newBufferWithBytes:&u length:sizeof(u) options:MTLResourceStorageModeShared];
        id<MTLBuffer> st = [g_device newBufferWithBytes:stop_f length:n * sizeof(float) options:MTLResourceStorageModeShared];
        id<MTLBuffer> co = [g_device newBufferWithBytes:col_f length:n * 4 * sizeof(float) options:MTLResourceStorageModeShared];
        id<MTLBuffer> cl = [g_device newBufferWithBytes:clip_f length:clip_bytes options:MTLResourceStorageModeShared];
        rc = submit(^(id<MTLComputeCommandEncoder> enc) {
            [enc setComputePipelineState:g_gradient];
            [enc setBuffer:pix offset:0 atIndex:0];
            [enc setBuffer:uni offset:0 atIndex:1];
            [enc setBuffer:st offset:0 atIndex:2];
            [enc setBuffer:co offset:0 atIndex:3];
            [enc setBuffer:cl offset:0 atIndex:4];
            dispatch2d(g_gradient, enc, width, height);
        });
        if (rc == 0) memcpy(pixels, pix.contents, pixels_len);
    }
    free(stop_f);
    free(col_f);
    free(clip_f);
    return rc;
}

int32_t pulse_metal_shadow(uint8_t *pixels, size_t pixels_len, uint32_t width, uint32_t height,
                           uint8_t cr, uint8_t cg, uint8_t cb, uint8_t ca,
                           const uint8_t *alphas, size_t alphas_len) {
    if (!pixels || pixels_len < (size_t)width * (size_t)height * 4) return -1;
    if (!alphas || alphas_len < (size_t)width * (size_t)height) return -1;
    if (!pulse_metal_init()) return -3;
    PulseShadowUniforms u;
    memset(&u, 0, sizeof(u));
    u.width = width; u.height = height;
    u.cr = cr; u.cg = cg; u.cb = cb; u.ca = ca;
    size_t alphas_bytes = (size_t)width * (size_t)height * sizeof(uint8_t);
    __block int rc = 0;
    @autoreleasepool {
        id<MTLBuffer> pix = [g_device newBufferWithBytes:pixels length:pixels_len options:MTLResourceStorageModeShared];
        id<MTLBuffer> alp = [g_device newBufferWithBytes:alphas length:alphas_bytes options:MTLResourceStorageModeShared];
        id<MTLBuffer> uni = [g_device newBufferWithBytes:&u length:sizeof(u) options:MTLResourceStorageModeShared];
        rc = submit(^(id<MTLComputeCommandEncoder> enc) {
            [enc setComputePipelineState:g_shadow];
            [enc setBuffer:pix offset:0 atIndex:0];
            [enc setBuffer:alp offset:0 atIndex:1];
            [enc setBuffer:uni offset:0 atIndex:2];
            dispatch2d(g_shadow, enc, width, height);
        });
        if (rc == 0) memcpy(pixels, pix.contents, pixels_len);
    }
    return rc;
}

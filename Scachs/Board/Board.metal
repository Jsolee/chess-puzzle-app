// The board: rendered pieces on their squares. Crystal and ceramic squares are drawn here, wood and marble are rendered
// textures. Tilting the phone drags a band of light across squares and pieces.
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float2 tilt;
    float  time;
    float  headroom;
    float2 reflexOrigin;
    float  reflexT;
    float  style;          // 1 crystal, 2 wood, 3 marble, 4 ceramic
    float  tilePixels;
    float  reduceFlash;
};
struct TileState { float4 tint; float dot; float wrong; float pad0; float pad1; };
struct PieceInstance { float2 center; float scale; float kind; float side; float alpha; float lift; float pad; };

struct VOut { float4 position [[position]]; float2 uv; };
struct POut { float4 position [[position]]; float2 uv; float2 boardUV; float alpha; float lift; float side; float pale; };

static inline float sstep(float a, float b, float x) { float t = clamp((x - a) / (b - a), 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }

static inline float sweepAt(float2 uv, float2 tilt, float width) {
    return exp(-pow((uv.x + uv.y - 1.35 - (tilt.x - tilt.y) * 1.4) / width, 2.0));
}

vertex VOut tileVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    VOut o; o.position = float4(p * 2.0 - 1.0, 0, 1); o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

fragment float4 tileFragment(VOut in [[stage_in]], constant Uniforms &U [[buffer(0)]], constant TileState *T [[buffer(1)]], texture2d<float> boardTex [[texture(1)]]) {
    constexpr sampler bs(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 p = in.uv * 8.0;
    float2 cell = min(floor(p), float2(7.0));
    float2 u = p - cell;
    int ix = int(cell.x), iy = int(cell.y);
    bool dark = ((ix + iy) & 1) == 1;
    float style = U.style;
    float3 accent = style < 1.5 ? float3(0.05, 0.72, 0.36) : style < 2.5 ? float3(0.95, 0.70, 0.08)
                  : style < 3.5 ? float3(0.95, 0.62, 0.05) : float3(0.16, 0.46, 0.95);

    float3 col;
    float g = saturate((u.x + u.y) * 0.5);
    float bevel = 1.0 - sstep(0.0, 0.035, min(u.x, u.y));
    if (style < 1.5) {                       // slabs of indigo glass with a lit bevel
        col = dark ? mix(float3(0.044, 0.055, 0.145), float3(0.028, 0.035, 0.098), g)
                   : mix(float3(0.205, 0.245, 0.425), float3(0.160, 0.192, 0.350), g);
        col += bevel * 0.045;
    } else if (style > 3.5) {                // matte slate and pale porcelain
        col = dark ? mix(float3(0.150, 0.172, 0.222), float3(0.128, 0.148, 0.194), g)
                   : mix(float3(0.560, 0.590, 0.660), float3(0.500, 0.532, 0.604), g);
        col += bevel * 0.018;
    } else {
        col = boardTex.sample(bs, in.uv).rgb;
    }
    float sweep = sweepAt(in.uv, U.tilt, 0.17);
    col = col * (1.0 + sweep * 0.20) + sweep * 0.010;

    constant TileState &S = T[iy * 8 + ix];
    col = mix(col, S.tint.rgb, S.tint.a);

    // The wave of light that runs out from the square of a solved move.
    float band = 0.0, wake = 0.0;
    if (U.reflexT >= 0.0) {
        float d = distance(in.uv, U.reflexOrigin);
        float front = U.reflexT * 1.15;
        band = exp(-pow((d - front) / 0.13, 2.0)) * sstep(1.9, 0.9, U.reflexT);
        wake = step(d, front) * exp(-max(U.reflexT - d / 1.15, 0.0) * 2.6);
    }
    col += accent * (band * (dark ? 0.55 : 0.22) + wake * 0.06) * (1.0 - U.reduceFlash * 0.7);

    // Legal moves: a bead, or a ring around what can be captured.
    if (S.dot > 1.5) {
        float d = length(u - 0.5);
        float ring = 1.0 - sstep(0.018, 0.03, abs(d - 0.455));
        col = mix(col, accent * 1.05, ring);
    } else if (S.dot > 0.5) {
        float d = length(u - 0.5);
        float bead = 1.0 - sstep(0.122, 0.135, d);
        float rim = sstep(0.09, 0.128, d);
        float3 nb = normalize(float3(u - 0.5, 0.18));
        float spec = pow(saturate(dot(nb, normalize(float3(-0.42, 0.7, 0.66)))), 24.0);
        col = mix(col, accent * (0.82 + 0.3 * rim) + spec * 1.2, bead);
    }
    col += float3(0.9, 0.08, 0.04) * S.wrong * (dark ? 0.55 : 0.32);
    return float4(min(col, U.headroom), 1.0);
}

// A piece stands on the foot of its square. The art's tallest tip sits 8% under its top edge,
// so at 1.11 even a king on the far rank stays on the board.
static POut pieceQuad(uint vid, constant PieceInstance &P, float size, float2 offset) {
    float2 q = float2(vid & 1, (vid >> 1) & 1);        // 0..1, y down
    float2 b = P.center + (q - 0.5) * size + float2(0, 0.52 - size * 0.5) + offset;
    POut o;
    o.position = float4(b.x / 4.0 - 1.0, 1.0 - b.y / 4.0, 0, 1);
    o.uv = float2((P.kind + q.x) / 6.0, (P.side + q.y) / 2.0);
    o.boardUV = b / 8.0;
    o.alpha = P.alpha; o.lift = P.lift; o.side = P.side; o.pale = P.pad;
    return o;
}

vertex POut pieceVertex(uint vid [[vertex_id]], uint iid [[instance_id]], constant PieceInstance *I [[buffer(0)]], constant Uniforms &U [[buffer(1)]]) {
    constant PieceInstance &P = I[iid];
    return pieceQuad(vid, P, 1.11 * P.scale, float2(0));
}

fragment float4 pieceFragment(POut in [[stage_in]], constant Uniforms &U [[buffer(0)]], texture2d<float> atlas [[texture(0)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float4 t = atlas.sample(s, in.uv, bias(-0.3));
    float a = t.a * in.alpha;
    // A thin rim keeps each piece apart from its square: dark around the white ones, pale around the black ones.
    float2 d = float2(5.0 / 2304.0, 5.0 / 768.0);
    float near = max(max(atlas.sample(s, in.uv + float2(d.x, 0), bias(-0.3)).a, atlas.sample(s, in.uv - float2(d.x, 0), bias(-0.3)).a),
                     max(atlas.sample(s, in.uv + float2(0, d.y), bias(-0.3)).a, atlas.sample(s, in.uv - float2(0, d.y), bias(-0.3)).a));
    float rim = saturate(near - t.a) * (in.pale < 0.5 ? 0.55 : 0.42) * in.alpha;
    float3 rimColour = in.pale < 0.5 ? float3(0.006, 0.008, 0.022) : float3(0.55, 0.66, 0.92);
    if (a < 0.002 && rim < 0.002) discard_fragment();
    float lum = dot(t.rgb, float3(0.333)) / max(t.a, 0.001);
    float3 rgb = t.rgb * in.alpha + sweepAt(in.boardUV, U.tilt, 0.09) * lum * lum * 0.6 * a;
    float3 under = rimColour * rim * (1.0 - a);
    return float4(min(rgb + under, U.headroom), a + rim * (1.0 - a));
}

// A soft pool of shade where the piece meets the board; it spreads and fades as the piece is lifted.
vertex POut shadowVertex(uint vid [[vertex_id]], uint iid [[instance_id]], constant PieceInstance *I [[buffer(0)]], constant Uniforms &U [[buffer(1)]]) {
    constant PieceInstance &P = I[iid];
    float2 q = float2(vid & 1, (vid >> 1) & 1);
    float2 size = float2(0.96, 0.40) * P.scale * (1.0 + P.lift * 0.25);
    float2 centre = P.center + float2(0.02 - U.tilt.x * 0.04, 0.40 + P.lift * 0.10);
    float2 b = centre + (q - 0.5) * size;
    POut o;
    o.position = float4(b.x / 4.0 - 1.0, 1.0 - b.y / 4.0, 0, 1);
    o.uv = q * 2.0 - 1.0;
    o.boardUV = b / 8.0;
    o.alpha = P.alpha; o.lift = P.lift; o.side = P.side;
    return o;
}

fragment float4 shadowFragment(POut in [[stage_in]]) {
    float d = length(in.uv);
    float a = (1.0 - sstep(0.25, 1.0, d)) * (0.55 - in.lift * 0.22) * in.alpha;
    return float4(0.0, 0.0, 0.0, a);
}

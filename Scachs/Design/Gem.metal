// Real-time cut stones, the same material as web/gem.js: one pass records the far side of the stone,
// the second traces light in and out of it, the third makes it bloom.
#include <metal_stdlib>
using namespace metal;

struct GemVertex { packed_float3 pos; packed_float3 normal; float shard; float inner; };

struct GemUniforms {
    float4x4 viewProj, model;
    float4 cam;
    float4 absorb;  // rgb, density
    float4 glow;    // rgb, strength
    float4 look;    // ior, kind, charge, fade
    float4 extra;   // fill, height of the fill line, light, broken
    float4 second;  // the other colour of a two-coloured stone
};

struct GemOut { float4 position [[position]]; float3 world, normal, object; float inner; };

static float3 gemSpin(float3 v, float3 k, float a) { return v * cos(a) + cross(k, v) * sin(a) + k * dot(k, v) * (1.0 - cos(a)); }

vertex GemOut gemVertex(uint id [[vertex_id]], const device GemVertex *mesh [[buffer(0)]],
                        constant GemUniforms &u [[buffer(1)]], constant float4 *shards [[buffer(2)]]) {
    GemVertex v = mesh[id];
    float3 p = float3(v.pos), n = float3(v.normal);
    GemOut o;
    o.object = p; o.inner = v.inner;
    if (u.extra.w > 0.5) {
        int i = int(v.shard + 0.5);
        float3 c = shards[i].xyz;
        float4 move = shards[26 + i], turn = shards[52 + i];
        p = gemSpin(p - c, turn.xyz, turn.w) * move.w + c + move.xyz;
        n = gemSpin(n, turn.xyz, turn.w);
    }
    float4 world = u.model * float4(p, 1.0);
    o.world = world.xyz;
    o.normal = (u.model * float4(n, 0.0)).xyz;
    o.position = u.viewProj * world;
    return o;
}

static float lamp(float3 d, float3 dir, float2 half_, float soft) {
    float f = dot(d, dir);
    if (f <= 0.0) return 0.0;
    float3 r = normalize(cross(dir, float3(0.0, 1.0, 0.001))), up = cross(r, dir);
    float2 q = abs(float2(dot(d, r), dot(d, up)) / f) - half_;
    return 1.0 - smoothstep(-soft, soft, max(q.x, q.y));
}

// A dark studio with a few hard lamps: as the stone turns, facets catch one and flare.
static float3 env(float3 d, float3 glow, float light) {
    float3 c = mix(float3(0.012, 0.013, 0.026), float3(0.10, 0.115, 0.17), smoothstep(-0.4, 0.9, d.y));
    c += float3(1.00, 0.98, 0.95) * 5.0 * lamp(d, normalize(float3(-0.55, 0.62, 0.56)), float2(0.20, 0.34), 0.06);
    c += float3(0.80, 0.88, 1.00) * 3.4 * lamp(d, normalize(float3( 0.93, 0.12, 0.34)), float2(0.05, 0.70), 0.03);
    c += float3(1.00, 0.86, 0.74) * 2.0 * lamp(d, normalize(float3(-0.97, -0.02, 0.12)), float2(0.06, 0.55), 0.03);
    c += float3(1.0) * 1.7 * lamp(d, normalize(float3( 0.10, 0.99, -0.05)), float2(0.55, 0.35), 0.20);
    c += float3(1.0) * 6.0 * lamp(d, normalize(float3( 0.42, 0.52, 0.74)), float2(0.035, 0.035), 0.012);
    c += float3(1.0) * 7.0 * lamp(d, normalize(float3(-0.20, 0.28, -0.94)), float2(0.05, 0.30), 0.015);
    c += float3(1.0) * 4.0 * lamp(d, normalize(float3( 0.66, -0.30, -0.69)), float2(0.16, 0.05), 0.015);
    c += glow * 2.6 * lamp(d, normalize(float3(0.05, -0.82, -0.57)), float2(0.75, 0.45), 0.35);
    c += glow * 1.5 * lamp(d, normalize(float3(0.75, 0.20, -0.63)), float2(0.30, 0.55), 0.25);
    return c * light;
}

static float gemHash(float3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
static float gemNoise(float3 x) {
    float3 i = floor(x), f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(gemHash(i), gemHash(i + float3(1, 0, 0)), f.x), mix(gemHash(i + float3(0, 1, 0)), gemHash(i + float3(1, 1, 0)), f.x), f.y),
               mix(mix(gemHash(i + float3(0, 0, 1)), gemHash(i + float3(1, 0, 1)), f.x), mix(gemHash(i + float3(0, 1, 1)), gemHash(i + float3(1, 1, 1)), f.x), f.y), f.z);
}
static float gemFbm(float3 p) { float a = 0.5, s = 0.0; for (int i = 0; i < 4; i++) { s += a * gemNoise(p); p *= 2.07; a *= 0.5; } return s; }

fragment float4 gemFar(GemOut in [[stage_in]], constant GemUniforms &u [[buffer(1)]]) {
    return float4(normalize(in.normal), distance(u.cam.xyz, in.world));
}

fragment float4 gemNear(GemOut in [[stage_in]], constant GemUniforms &u [[buffer(1)]], texture2d<float> far [[texture(0)]]) {
    float3 N = normalize(in.normal), V = normalize(u.cam.xyz - in.world);
    if (dot(N, V) < 0.0) N = -N;
    float cosi = saturate(dot(N, V));
    float ior = u.look.x, charge = u.look.z, light = u.extra.z;
    int kind = int(u.look.y);
    float3 absorbed = u.absorb.rgb, glow = u.glow.rgb;
    float F0 = pow((ior - 1.0) / (ior + 1.0), 2.0);
    float F = F0 + (1.0 - F0) * pow(1.0 - cosi, 5.0);
    float3 mirror = env(reflect(-V, N), glow, light);
    float4 behind = far.read(uint2(in.position.xy));
    float3 Nb = dot(behind.xyz, behind.xyz) > 0.1 ? normalize(behind.xyz) : -N;
    float thick = clamp(behind.a - distance(u.cam.xyz, in.world), 0.12, 2.2);
    float3 color;
    float3 stars = 0.0;
    if (kind >= 5) {
        // Two colours in one stone, laid out five ways; then cut and lit like any clear one.
        float3 o = in.object;
        float t = 0.0;
        if (kind == 5) {
            t = smoothstep(0.72, 1.22, o.y + (gemFbm(o * 2.0) - 0.5) * 0.6);
        } else if (kind == 6) {                       // changes with the angle it is seen from
            t = smoothstep(0.25, 0.75, 0.5 + 0.5 * sin(N.x * 3.2 + N.y * 2.1 + cosi * 3.0));
        } else if (kind == 7) {                       // flecks that light as it turns
            float3 q = o * 24.0 + floor(refract(-V, N, 0.7) * 3.0);
            // Round points of light, not the squares of the grid they sit on.
            stars = mix(u.second.rgb, float3(1.0), 0.5) * pow(gemHash(floor(q)), 40.0) * 5.0 * smoothstep(0.5, 0.05, length(fract(q) - 0.5));
        } else if (kind == 8) {                       // bands through the rock
            t = smoothstep(-0.2, 0.2, sin(o.y * 10.0 + gemFbm(o * 1.8) * 6.0));
        } else {                                      // aurora: sheets of colour that slide
            t = 0.5 + 0.5 * sin(o.y * 3.0 + o.x * 2.2 + N.x * 4.0 + cosi * 5.0);
        }
        absorbed = mix(absorbed, u.second.rgb, t);
        glow = mix(glow, u.second.rgb, t);
        kind = 0;
    }
    if (kind == 0) {
        float3 body;
        for (int c = 0; c < 3; c++) {
            float bend = ior + float(c - 1) * 0.045;     // dispersion: each colour bends its own way
            float3 T = refract(-V, N, 1.0 / bend);
            float3 inside = -Nb;
            if (dot(T, inside) > 0.0) inside = -inside;
            float3 out_ = refract(T, inside, bend);
            float lost = 1.0;
            if (dot(out_, out_) < 0.01) {                // trapped: bounce once more off a facet inside
                float3 bounce = reflect(T, inside);
                out_ = reflect(bounce, normalize(floor(bounce * 3.0) + 0.5));
                lost = 0.85;
            }
            body[c] = env(out_, glow, light)[c] * lost;
        }
        float3 absorb = pow(absorbed, float3(thick * u.absorb.a * 1.55));
        // Facets behind facets: a mosaic of dark and lit patches that shifts as it turns.
        float3 deep = in.object * 4.2 + refract(-V, N, 0.62) * 2.3;
        float cell = gemHash(floor(deep + 0.45 * floor(deep.yzx * 1.7)));
        float mosaic = 0.16 + 2.1 * cell * cell * cell;
        float spark = pow(gemHash(floor(deep * 1.9) + 7.0), 14.0) * 7.0;
        color = body * absorb * mosaic * 1.5 + absorb * (glow * u.glow.a * 1.1 * mosaic + spark * 0.55);
        color = mix(color, mirror, saturate(F * 1.7)) + mirror * 0.08 + stars;
    } else {
        float3 p = in.object * 2.4;
        float wrap = saturate(dot(N, normalize(float3(-0.5, 0.7, 0.5))) * 0.6 + 0.4);
        if (kind == 1) {                              // jade: clouded green, a waxy glow from within
            float v = gemFbm(p + gemFbm(p * 1.7) * 1.8);
            float3 base = mix(float3(0.015, 0.14, 0.07), float3(0.34, 0.70, 0.45), smoothstep(0.30, 0.72, v));
            color = base * (0.35 + wrap * 0.9) + glow * 0.10 * pow(1.0 - cosi, 2.0);
        } else if (kind == 2) {                       // lapis: deep blue, flecks of gold
            float3 base = mix(float3(0.008, 0.014, 0.10), float3(0.04, 0.09, 0.48), gemFbm(p * 1.3));
            float fleck = smoothstep(0.78, 0.86, gemNoise(p * 7.0)) * smoothstep(0.45, 0.65, gemFbm(p * 2.0));
            color = base * (0.35 + wrap) + float3(1.0, 0.72, 0.25) * fleck * (0.4 + wrap * 1.4);
        } else if (kind == 3) {                       // opal: milk with colours that move as you turn it
            float a = cosi * 2.2 + gemFbm(p * 1.6) * 3.6 + dot(N, float3(0.7, 0.2, 0.4));
            float3 play = 0.5 + 0.5 * cos(6.2832 * (a + float3(0.0, 0.33, 0.67)));
            float flake = smoothstep(0.36, 0.62, gemFbm(p * 2.6 + 4.0));
            color = float3(0.34, 0.37, 0.46) * (0.35 + wrap * 0.85) + play * flake * 0.95 + play.zxy * 0.10;
        } else {                                      // obsidian: black glass, a violet edge
            color = float3(0.004, 0.003, 0.010) + glow * 0.30 * pow(1.0 - cosi, 3.0);
            F = 0.09 + 0.91 * pow(1.0 - cosi, 4.0);
        }
        color += mirror * saturate(F * 1.5 + 0.03);
    }
    float alpha = 0.97;
    // Not yet filled: the part above the line is grey and thin.
    if (u.extra.x < 1.0) {
        if (in.object.y > u.extra.y) { color = float3(dot(color, float3(0.299, 0.587, 0.114)) * 0.34); alpha = 0.55; }
        color += mix(glow, float3(1.0), 0.6) * 2.4 * (1.0 - smoothstep(0.0, 0.025, abs(in.object.y - u.extra.y))) * step(0.001, u.extra.x);
    }
    if (charge > 0.0) {
        // Light building inside; the faces the cracks open onto are white hot.
        color += glow * charge * charge * (0.12 + 0.75 * pow(1.0 - cosi, 1.5));
        if (in.inner > 0.5) color = mix(color, mix(glow, float3(1.0), charge * 0.8) * (2.0 + 9.0 * charge), saturate(charge * 1.6));
    }
    return float4(color, alpha) * u.look.w;
}

struct GemQuad { float4 position [[position]]; float2 uv; };

vertex GemQuad gemQuad(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    return { float4(p * 2.0 - 1.0, 0.0, 1.0), float2(p.x, 1.0 - p.y) };
}

struct GemGrade {
    float4 tint;
    float4 flash;   // amount, centre x, centre y, width over height
    float4 screen;  // how far past white the screen goes (0: it cannot), bloom
};

static float3 aces(float3 x) { return saturate((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14)); }

fragment float4 gemGrade(GemQuad in [[stage_in]], constant GemGrade &g [[buffer(0)]], texture2d<float> colour [[texture(0)]]) {
    constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float4 c = colour.sample(s, in.uv, level(0));
    float3 bloom = 0.0;
    float2 size = float2(colour.get_width(), colour.get_height());
    for (int l = 2; l <= 6; l++) {
        float2 px = exp2(float(l)) / size;
        float3 sum = colour.sample(s, in.uv + px * float2(0.7, 0.4), level(l)).rgb + colour.sample(s, in.uv - px * float2(0.7, 0.4), level(l)).rgb
                   + colour.sample(s, in.uv + px * float2(-0.4, 0.7), level(l)).rgb + colour.sample(s, in.uv - px * float2(-0.4, 0.7), level(l)).rgb;
        bloom += max(sum * 0.25 - 0.78, 0.0) * (l < 4 ? 0.5 : 0.8);
    }
    float3 light = bloom * g.screen.y;
    if (g.flash.x > 0.0) {
        float d = length((in.uv - g.flash.yz) * float2(g.flash.w, 1.0));
        float edge = smoothstep(0.0, 0.22, in.uv.y) * smoothstep(0.0, 0.22, 1.0 - in.uv.y);
        light += mix(float3(1.0), g.tint.rgb, smoothstep(0.0, 0.5, d)) * g.flash.x * 3.0 * exp(-d * 3.2) * edge;
    }
    float3 x = c.rgb * 1.05 + light;
    float3 rgb = aces(x);
    float a = saturate(max(c.a, dot(aces(light), float3(0.333)) * 1.4));
    if (g.screen.x > 0.0) {
        // On an XDR screen the glints go past white.
        rgb = pow(rgb, float3(1.15)) + min(max(x - 2.2, 0.0) * 0.22, g.screen.x);
        return float4(rgb, a);
    }
    return float4(min(pow(rgb, float3(1.0 / 2.2)), a), a);
}

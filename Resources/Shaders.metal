#include <metal_stdlib>
using namespace metal;

// ---------------------------------------------------------------------------
// Final Lightweight, Anti-Aliased, Flicker-Free Metal PBR Baker Shaders
// Used ONLY to bake high-resolution 4x supersampled cached sprites when appearance changes!
// Zero continuous GPU overhead while cruising on desktop.
// ---------------------------------------------------------------------------
struct FrameUniforms {
    float4x4 viewProj;
    float4x4 lightViewProj;
    float4x4 carModel;
    float3   cameraPos;         float lightingIntensity;
    float3   keyLightDir;       float ambientLighting;
    float3   paintColor;        float paintMetallic;
    float3   rimColor;          float paintRoughness;
    float3   caliperColor;      float clearcoatIntensity;
    float3   headlightColor;    float headlightBrightness;
    float    reflectionIntensity;
    float    shadowIntensity;
    float    windowTint;
    float    headlightsOn;
    float    taillightsOn;
    float    braking;
    float    sideDecalEnabled;
    float    _pad0;
    float4   wheelPos0;
    float4   wheelPos1;
    float4   wheelPos2;
    float4   wheelPos3;
};

struct ObjectUniforms {
    float4x4 model;
    float4x4 normalMat;
    uint     materialID;
    uint     _pad1;
    uint     _pad2;
    uint     _pad3;
};

struct VertexIn {
    packed_float3 pos;
    packed_float3 norm;
    packed_float2 uv;
    float         ao;
};

struct Varyings {
    float4 position [[position]];
    float3 worldPos;
    float3 worldNorm;
    float3 localPos;
    float3 localNorm;
    float  ao;
    float4 shadowCoord;
};

static inline float D_GGX(float ndh, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float d = ndh * ndh * (a2 - 1.0) + 1.0;
    return a2 / max(3.14159265 * d * d, 1e-5);
}

static inline float G_SmithGGX(float ndv, float ndl, float rough) {
    float k = (rough + 1.0) * (rough + 1.0) * 0.125;
    float g1 = ndv / (ndv * (1.0 - k) + k);
    float g2 = ndl / (ndl * (1.0 - k) + k);
    return g1 * g2;
}

static inline float3 F_Schlick(float cosTheta, float3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

static inline float3 F_SchlickRough(float cosTheta, float3 F0, float rough) {
    return F0 + (max(float3(1.0 - rough), F0) - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

static inline float3 acesToneMap(float3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

static inline float3 linearToSRGB(float3 c) {
    return pow(clamp(c, 0.0, 1.0), float3(1.0 / 2.2));
}

static inline float sampleShadowPCF(depth2d<float> shadowMap, float4 sc, float ndl) {
    float3 proj = sc.xyz / sc.w;
    float2 uv = proj.xy * float2(0.5, -0.5) + 0.5;
    if (uv.x < 0.002 || uv.x > 0.998 || uv.y < 0.002 || uv.y > 0.998 || proj.z > 1.0) return 1.0;
    constexpr sampler sClamp(coord::normalized, filter::linear, address::clamp_to_edge, compare_func::less_equal);
    float bias = max(0.0020 * (1.0 - ndl), 0.0009);
    float2 texel = float2(1.0 / float(shadowMap.get_width()), 1.0 / float(shadowMap.get_height()));
    float sum = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            sum += shadowMap.sample_compare(sClamp, uv + float2(x, y) * texel * 1.35, proj.z - bias);
        }
    }
    return sum / 9.0;
}

// ---------------------------------------------------------------------------
// 1. Directional Shadow Depth Pass
// ---------------------------------------------------------------------------
vertex float4 v_shadow(const device VertexIn *verts [[buffer(0)]],
                       uint vid [[vertex_id]],
                       constant FrameUniforms &frame [[buffer(1)]],
                       constant ObjectUniforms &obj [[buffer(2)]]) {
    return frame.lightViewProj * (obj.model * float4(float3(verts[vid].pos), 1.0));
}

// ---------------------------------------------------------------------------
// 2. Main PBR + Cartoon-Polished Baked Sprite Pass (ZERO high-freq shimmer!)
// ---------------------------------------------------------------------------
vertex Varyings v_car(const device VertexIn *verts [[buffer(0)]],
                      uint vid [[vertex_id]],
                      constant FrameUniforms &frame [[buffer(1)]],
                      constant ObjectUniforms &obj [[buffer(2)]]) {
    VertexIn v = verts[vid];
    float4 wp = obj.model * float4(float3(v.pos), 1.0);
    Varyings o;
    o.position = frame.viewProj * wp;
    o.worldPos = wp.xyz;
    o.worldNorm = normalize((obj.normalMat * float4(float3(v.norm), 0.0)).xyz);
    o.localPos = float3(v.pos);
    o.localNorm = float3(v.norm);
    o.ao = v.ao;
    o.shadowCoord = frame.lightViewProj * wp;
    return o;
}

fragment float4 f_car(Varyings in [[stage_in]],
                      constant FrameUniforms &frame [[buffer(0)]],
                      constant ObjectUniforms &obj [[buffer(1)]],
                      texturecube<float> envCube [[texture(0)]],
                      texturecube<float> irrCube [[texture(1)]],
                      texture2d<float> brdfLUT [[texture(2)]],
                      depth2d<float> shadowMap [[texture(3)]],
                      texture2d<float> decalTex [[texture(4)]]) {
    constexpr sampler sEnv(filter::linear, mip_filter::linear, address::clamp_to_edge);
    constexpr sampler sLUT(filter::linear, address::clamp_to_edge);
    // FULL mipmapped trilinear + 8x anisotropic filtering -> ZERO flickering on PORSCHE decal!
    constexpr sampler sDecal(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(8));

    float3 N = normalize(in.worldNorm);
    float3 V = normalize(frame.cameraPos - in.worldPos);
    if (dot(N, V) < 0.0) N = -N;

    uint mid = obj.materialID;
    float3 albedo = float3(0.05);
    float metallic = 0.0;
    float roughness = 0.5;
    float clearcoat = 0.0;
    float clearcoatRough = 0.036;
    float alpha = 1.0;
    float3 emissive = float3(0.0);
    float isGlass = 0.0;

    switch (mid) {
        case 0: // Body Paint (Finish-aware: Gloss / Satin / Metallic / Matte)
            albedo = pow(clamp(frame.paintColor, 0.002, 1.0), float3(2.2));
            metallic = frame.paintMetallic;
            roughness = frame.paintRoughness;
            clearcoat = frame.clearcoatIntensity;
            // Classic un-mirrored factory "PORSCHE" lower-side decal (full mipmapped, flicker-free!)
            if (frame.sideDecalEnabled > 0.5 && abs(in.localNorm.z) > 0.62 &&
                in.localPos.x > -0.52 && in.localPos.x < 0.62 &&
                in.localPos.y > 0.215 && in.localPos.y < 0.375) {
                float u = in.localPos.z > 0.0
                    ? (in.localPos.x - (-0.52)) / 1.14
                    : (0.62 - in.localPos.x) / 1.14;
                float v = (0.375 - in.localPos.y) / 0.160;
                float4 dec = decalTex.sample(sDecal, float2(u, v));
                if (dec.a > 0.01) {
                    float paintLuma = dot(albedo, float3(0.299, 0.587, 0.114));
                    float3 decalColor = paintLuma < 0.22 ? float3(0.88, 0.91, 0.96) : float3(0.025, 0.028, 0.034);
                    albedo = mix(albedo, decalColor, clamp(dec.a * 1.05, 0.0, 1.0));
                    metallic = mix(metallic, 0.12, dec.a);
                    roughness = mix(roughness, 0.30, dec.a);
                }
            }
            break;
        case 1: // Trim Black
            albedo = float3(0.015, 0.017, 0.020);
            metallic = 0.28;
            roughness = 0.36;
            break;
        case 2: // Smooth Matte Rubber (tires, impact bumper strips, bellows)
            albedo = float3(0.018, 0.020, 0.023);
            metallic = 0.0;
            roughness = 0.78;
            break;
        case 3: // Sleek Dark Tinted Glass
            albedo = float3(0.014, 0.022, 0.032);
            metallic = 0.0;
            roughness = 0.04;
            clearcoat = 1.0;
            clearcoatRough = 0.025;
            isGlass = 1.0;
            break;
        case 4: // Chrome Bezels
            albedo = float3(0.86, 0.88, 0.90);
            metallic = 0.96;
            roughness = 0.10;
            break;
        case 5: // Headlight Lens (configurable brightness & Kelvin color temperature!)
            albedo = mix(float3(0.75, 0.78, 0.82), frame.headlightColor, frame.headlightsOn);
            metallic = 0.10;
            roughness = 0.12;
            clearcoat = 0.9;
            emissive = frame.headlightColor * (frame.headlightsOn > 0.5 ? 2.1 * frame.headlightBrightness : 0.02);
            break;
        case 6: // Amber Indicators
            albedo = float3(0.76, 0.26, 0.02);
            metallic = 0.04;
            roughness = 0.16;
            clearcoat = 0.8;
            emissive = float3(0.95, 0.36, 0.03) * (frame.headlightsOn > 0.5 ? 0.50 : 0.04);
            break;
        case 7: // Rear Crimson Reflector Bar
            albedo = float3(0.42, 0.015, 0.018);
            metallic = 0.08;
            roughness = 0.18;
            clearcoat = 0.85;
            emissive = float3(0.55, 0.025, 0.025) * (frame.taillightsOn > 0.5 ? 0.45 : 0.05);
            break;
        case 8: // Outer Rear Taillights / Brake Lights
            albedo = float3(0.62, 0.02, 0.022);
            metallic = 0.06;
            roughness = 0.15;
            clearcoat = 0.9;
            emissive = float3(1.0, 0.06, 0.03) * (frame.taillightsOn > 0.5 ? (0.48 + 2.4 * frame.braking) : (1.8 * frame.braking));
            break;
        case 9: // Rim Finish (user-selected Rim Color: Silver / Black / Gold / Gunmetal)
            albedo = pow(clamp(frame.rimColor, 0.01, 1.0), float3(2.2));
            metallic = 0.88;
            roughness = 0.19;
            break;
        case 10: // Rim Recessed Center Bowl
            albedo = float3(0.020, 0.022, 0.025);
            metallic = 0.22;
            roughness = 0.42;
            break;
        case 11: // Interior Dark
            albedo = float3(0.020, 0.022, 0.026);
            metallic = 0.0;
            roughness = 0.90;
            break;
        case 12: // Underbody & Wheel Wells
            albedo = float3(0.010, 0.011, 0.013);
            metallic = 0.10;
            roughness = 0.90;
            break;
        case 13: // Exhaust Pipe
            albedo = float3(0.46, 0.45, 0.44);
            metallic = 0.88;
            roughness = 0.30;
            break;
        case 14: // Brake Disc Rotor
            albedo = float3(0.40, 0.41, 0.43);
            metallic = 0.84;
            roughness = 0.42;
            break;
        case 15: // Crest Gold Emblem
            albedo = float3(0.80, 0.60, 0.20);
            metallic = 0.90;
            roughness = 0.22;
            clearcoat = 0.7;
            break;
        case 16: // Rear License Plate
            albedo = float3(0.055, 0.068, 0.088);
            metallic = 0.22;
            roughness = 0.42;
            break;
        default:
            break;
    }

    float ndv = max(dot(N, V), 0.001);
    float ao = mix(1.0, clamp(in.ao, 0.18, 1.0), 0.72);

    float3 L = normalize(frame.keyLightDir);
    float3 H = normalize(L + V);
    float ndl = max(dot(N, L), 0.0);
    float ndh = max(dot(N, H), 0.0);
    float hdv = max(dot(H, V), 0.0);

    float shadow = mix(1.0, sampleShadowPCF(shadowMap, in.shadowCoord, ndl), clamp(frame.shadowIntensity * 0.95, 0.0, 0.88));

    float3 F0 = mix(float3(0.04), albedo, metallic);
    float3 F = F_Schlick(hdv, F0);
    float D = D_GGX(ndh, roughness);
    float G = G_SmithGGX(ndv, max(ndl, 0.001), roughness);
    float3 spec = (D * G * F) / max(4.0 * ndv * max(ndl, 0.001), 1e-4);
    float3 kD = (1.0 - F) * (1.0 - metallic);
    float3 keyRadiance = float3(2.35, 2.28, 2.18) * frame.lightingIntensity;
    float3 direct = (kD * albedo / 3.14159265 + spec) * keyRadiance * ndl * shadow;

    // Soft cool fill light
    float3 L2 = normalize(float3(-0.70, 0.52, -0.45));
    direct += (kD * albedo / 3.14159265) * float3(0.65, 0.74, 0.88) * frame.ambientLighting * max(dot(N, L2), 0.0) * 0.55;

    // HDR Studio IBL Reflections
    float3 R = reflect(-V, N);
    float maxMip = float(max(1u, envCube.get_num_mip_levels()) - 1u);
    float3 prefilt = envCube.sample(sEnv, R, level(roughness * maxMip)).rgb;
    float3 irr = irrCube.sample(sEnv, N).rgb;
    float2 envBRDF = brdfLUT.sample(sLUT, float2(ndv, roughness)).rg;
    float3 F_ibl = F_SchlickRough(ndv, F0, roughness);
    float3 kD_ibl = (1.0 - F_ibl) * (1.0 - metallic);
    float3 iblDiffuse = kD_ibl * irr * albedo * 0.65 * frame.ambientLighting;
    float3 iblSpec = prefilt * (F_ibl * envBRDF.x + envBRDF.y) * frame.reflectionIntensity * frame.lightingIntensity;

    float3 color = direct + (iblDiffuse * ao) + (iblSpec * mix(1.0, ao, 0.40)) + emissive;

    // Dual-lobe clearcoat
    if (clearcoat > 0.01) {
        float ccF = 0.04 + 0.96 * pow(1.0 - ndv, 5.0);
        float ccDirect = D_GGX(ndh, clearcoatRough) * G_SmithGGX(ndv, max(ndl, 0.001), clearcoatRough) * ccF / max(4.0 * ndv * max(ndl, 0.001), 1e-4);
        float3 ccEnv = envCube.sample(sEnv, R, level(clearcoatRough * maxMip)).rgb;
        color += (ccDirect * keyRadiance * ndl * shadow + ccEnv * ccF * 0.88 * frame.reflectionIntensity * frame.lightingIntensity) * clearcoat;
    }

    if (isGlass > 0.5) {
        float tint = clamp(frame.windowTint, 0.2, 1.0);
        float fresnel = 0.055 + 0.945 * pow(1.0 - ndv, 4.0);
        alpha = clamp(mix(0.42, 0.92, tint) + fresnel * 0.22, 0.42, 0.98);
        float3 tintBase = mix(float3(0.020, 0.034, 0.048), float3(0.005, 0.010, 0.016), tint);
        color = mix(tintBase, color * 0.72, clamp(fresnel * 0.82 + 0.16, 0.0, 0.86));
    }

    // Playful crisp cartoon/die-cast contrast punch
    if (isGlass < 0.5) {
        color = color * (0.94 + 0.14 * smoothstep(0.18, 0.78, ndl));
    }

    return float4(color * alpha, alpha);
}

// ---------------------------------------------------------------------------
// 3. Dedicated Shadow Sprite Pass (cached cleanly once!)
// ---------------------------------------------------------------------------
struct ShadowPlaneVOut {
    float4 position [[position]];
    float3 worldPos;
    float4 shadowCoord;
};

vertex ShadowPlaneVOut v_shadow_plane(uint vid [[vertex_id]],
                                      constant FrameUniforms &frame [[buffer(0)]]) {
    float2 quad[6] = {
        float2(-1, -1), float2( 1, -1), float2( 1,  1),
        float2(-1, -1), float2( 1,  1), float2(-1,  1)
    };
    float2 p = quad[vid];
    float3 wp3 = float3(p.x * 3.8, -0.002, p.y * 2.8);
    ShadowPlaneVOut o;
    o.position = frame.viewProj * float4(wp3, 1.0);
    o.worldPos = wp3;
    o.shadowCoord = frame.lightViewProj * float4(wp3, 1.0);
    return o;
}

fragment float4 f_shadow_plane(ShadowPlaneVOut in [[stage_in]],
                               constant FrameUniforms &frame [[buffer(0)]],
                               depth2d<float> shadowMap [[texture(0)]]) {
    float shadowAlpha = 0.0;
    float lit = sampleShadowPCF(shadowMap, in.shadowCoord, 0.85);
    float crisp = smoothstep(0.08, 0.90, 1.0 - lit);
    shadowAlpha = max(shadowAlpha, crisp * frame.shadowIntensity * 0.92);

    float4 wheels[4] = { frame.wheelPos0, frame.wheelPos1, frame.wheelPos2, frame.wheelPos3 };
    float tireContact = 0.0;
    for (int i = 0; i < 4; i++) {
        float d = length((in.worldPos.xz - wheels[i].xz) / float2(0.36, 0.25));
        tireContact = max(tireContact, exp(-d * d * 3.0) * 0.88);
    }
    float dCar = length(float2(in.worldPos.x / 2.15, in.worldPos.z / 0.86));
    float belly = smoothstep(1.18, 0.30, dCar) * 0.64;
    shadowAlpha = clamp(max(shadowAlpha, max(tireContact, belly) * max(0.42, frame.shadowIntensity)), 0.0, 0.86);
    if (shadowAlpha < 0.002) discard_fragment();
    return float4(0.0, 0.0, 0.0, shadowAlpha);
}

// ---------------------------------------------------------------------------
// 4. Clean ACES Tone Mapping + Linear-to-sRGB Output (Zero Halos!)
// ---------------------------------------------------------------------------
struct PostVOut { float4 position [[position]]; float2 uv; };

vertex PostVOut v_fullscreen(uint vid [[vertex_id]]) {
    float2 pos[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    PostVOut o;
    o.position = float4(pos[vid], 0.0, 1.0);
    o.uv = float2(pos[vid].x * 0.5 + 0.5, 0.5 - pos[vid].y * 0.5);
    return o;
}

fragment float4 f_post(PostVOut in [[stage_in]],
                       texture2d<float> hdrTex [[texture(0)]]) {
    constexpr sampler sLin(filter::linear, address::clamp_to_edge);
    float4 src = hdrTex.sample(sLin, in.uv);
    float a = clamp(src.a, 0.0, 1.0);
    if (a < 0.001) return float4(0.0);
    float3 colHDR = src.rgb / a;
    float3 mapped = linearToSRGB(acesToneMap(colHDR));
    return float4(mapped * a, a);
}

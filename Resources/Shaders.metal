#include <metal_stdlib>
using namespace metal;

// ---------------------------------------------------------------------------
// Shared Uniforms (must match Renderer.swift layout byte-for-byte!)
// ---------------------------------------------------------------------------
struct FrameUniforms {
    float4x4 viewProj;
    float4x4 lightViewProj;
    float4x4 carModel;
    float4x4 prevViewProj;
    float3   cameraPos;     float time;
    float3   keyLightDir;   float lightingIntensity;
    float3   paintColor;    float paintMetallic;
    float    clearcoatIntensity;
    float    reflectionQuality;
    float    aoIntensity;
    float    shadowIntensity;
    float    textureQuality;
    float    exposure;
    float    headlightsOn;
    float    braking;
    float    aoEnabled;
    float    shadowEnabled;
    float    contactShadows;
    float    ssaoEnabled;
    float    bloomEnabled;
    float    motionBlurEnabled;
    float    aaMode; // 0=off, 1=fxaa, 2=msaa
    float    sideDecalEnabled;
    float    stylizedLook;
    float    windowTint;
    float    hopHeight;
    float    _pad0;
    float    _pad1;
    float    _pad2;
    float2   invResolution;
    float2   carVelocityScreen;
    float4   wheelPos0; // xyz = FL world pos, w = contact shadow strength
    float4   wheelPos1; // xyz = FR
    float4   wheelPos2; // xyz = RL
    float4   wheelPos3; // xyz = RR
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
    float2 uv;
    float  ao;
    float4 shadowCoord;
};

// ---------------------------------------------------------------------------
// Noise & Procedural Micro-Metallic Flakes (no blurry low-res textures!)
// ---------------------------------------------------------------------------
static inline float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static inline float3 flakeNormal(float3 worldPos, float3 N, float scale, float strength) {
    // Stable object-space-like micro-flake shimmer across curved automotive panels
    float2 cell = floor(worldPos.xz * scale + worldPos.y * scale * 0.73);
    float h1 = hash21(cell);
    float h2 = hash21(cell + 17.3);
    float3 tang = normalize(cross(N, abs(N.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0)));
    float3 bitg = cross(N, tang);
    return normalize(N + (tang * (h1 - 0.5) + bitg * (h2 - 0.5)) * strength);
}

// ---------------------------------------------------------------------------
// Physically Based Cook-Torrance GGX + Dual-Lobe Clearcoat Helpers
// ---------------------------------------------------------------------------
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

// ACES Filmic Tone Mapping (Krzysztof Narkowicz fit)
static inline float3 acesToneMap(float3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

static inline float3 linearToSRGB(float3 c) {
    return pow(clamp(c, 0.0, 1.0), float3(1.0 / 2.2));
}

// Soft 9-tap PCF Shadow Sampling with bias to prevent acne & detached peter-panning
static inline float sampleShadowPCF(depth2d<float> shadowMap, float4 sc, float ndl) {
    float3 proj = sc.xyz / sc.w;
    float2 uv = proj.xy * float2(0.5, -0.5) + 0.5;
    if (uv.x < 0.002 || uv.x > 0.998 || uv.y < 0.002 || uv.y > 0.998 || proj.z > 1.0) {
        return 1.0;
    }
    constexpr sampler sClamp(coord::normalized, filter::linear, address::clamp_to_edge, compare_func::less_equal);
    float bias = max(0.0018 * (1.0 - ndl), 0.0008);
    float2 texel = float2(1.0 / float(shadowMap.get_width()), 1.0 / float(shadowMap.get_height()));
    float sum = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float2 o = float2(x, y) * texel * 1.45;
            sum += shadowMap.sample_compare(sClamp, uv + o, proj.z - bias);
        }
    }
    return sum / 9.0;
}

// ---------------------------------------------------------------------------
// 1. Shadow Map Depth Pass
// ---------------------------------------------------------------------------
vertex float4 v_shadow(const device VertexIn *verts [[buffer(0)]],
                       uint vid [[vertex_id]],
                       constant FrameUniforms &frame [[buffer(1)]],
                       constant ObjectUniforms &obj [[buffer(2)]]) {
    float4 wp = obj.model * float4(float3(verts[vid].pos), 1.0);
    return frame.lightViewProj * wp;
}

// ---------------------------------------------------------------------------
// 2. Main PBR 1979 Porsche 911 SC Pass
// ---------------------------------------------------------------------------
vertex Varyings v_car(const device VertexIn *verts [[buffer(0)]],
                      uint vid [[vertex_id]],
                      constant FrameUniforms &frame [[buffer(1)]],
                      constant ObjectUniforms &obj [[buffer(2)]]) {
    VertexIn v = verts[vid];
    float4 localP = float4(float3(v.pos), 1.0);
    float4 wp = obj.model * localP;
    float3 wn = normalize((obj.normalMat * float4(float3(v.norm), 0.0)).xyz);
    Varyings o;
    o.position = frame.viewProj * wp;
    o.worldPos = wp.xyz;
    o.worldNorm = wn;
    o.localPos = float3(v.pos);
    o.localNorm = float3(v.norm);
    o.uv = float2(v.uv);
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

    float3 N = normalize(in.worldNorm);
    float3 V = normalize(frame.cameraPos - in.worldPos);
    if (dot(N, V) < 0.0) N = -N; // thin double-sided glass/panel safety

    uint mid = obj.materialID;

    // Default material parameters (converted sRGB paint input -> linear)
    float3 albedo = float3(0.05);
    float metallic = 0.0;
    float roughness = 0.5;
    float clearcoat = 0.0;
    float clearcoatRough = 0.045;
    float alpha = 1.0;
    float3 emissive = float3(0.0);
    float isPaint = 0.0;
    float isGlass = 0.0;

    // Match Blender export MAT_* IDs
    switch (mid) {
        case 0: // Body Paint (deeper, richer glossy finish with subtle metallic sheen!)
            albedo = pow(clamp(frame.paintColor, 0.002, 1.0), float3(2.2));
            metallic = frame.paintMetallic;
            roughness = frame.stylizedLook > 0.5 ? 0.16 : mix(0.29, 0.21, clamp(frame.textureQuality, 0.0, 1.0));
            clearcoat = 1.0;
            clearcoatRough = frame.stylizedLook > 0.5 ? 0.032 : 0.042;
            isPaint = 1.0;
            // Classic vintage factory "PORSCHE" lower-side decal stripe on BOTH doors (un-mirrored!)
            if (frame.sideDecalEnabled > 0.5 && obj.materialID == 0 && abs(in.localNorm.z) > 0.65 &&
                in.localPos.x > -0.50 && in.localPos.x < 0.60 &&
                in.localPos.y > 0.215 && in.localPos.y < 0.375) {
                float u = in.localPos.z > 0.0
                    ? (in.localPos.x - (-0.50)) / 1.10
                    : (0.60 - in.localPos.x) / 1.10;
                float v = (0.375 - in.localPos.y) / 0.160;
                float4 dec = decalTex.sample(sLUT, float2(u, v));
                if (dec.a > 0.02) {
                    // Use crisp light silver-cream lettering on dark paints, deep obsidian on light paints
                    float paintLuma = dot(albedo, float3(0.299, 0.587, 0.114));
                    float3 decalColor = paintLuma < 0.22 ? float3(0.86, 0.89, 0.94) : float3(0.025, 0.028, 0.034);
                    albedo = mix(albedo, decalColor, dec.a * 0.94);
                    metallic = mix(metallic, 0.18, dec.a);
                    roughness = mix(roughness, 0.28, dec.a);
                }
            }
            break;
        case 1: // Trim Black (anodized window surrounds, door handles, engine grille)
            albedo = float3(0.015, 0.016, 0.018);
            metallic = 0.35;
            roughness = 0.34;
            break;
        case 2: // Vulcanized Rubber (tires, impact bumper strips, bellows, rocker trim)
            albedo = float3(0.018, 0.019, 0.021);
            metallic = 0.0;
            roughness = 0.78;
            break;
        case 3: // Automotive Glass (Fresnel reflection + subtle interior transmission!)
            albedo = float3(0.02, 0.035, 0.048);
            metallic = 0.0;
            roughness = 0.035;
            clearcoat = 1.0;
            clearcoatRough = 0.02;
            isGlass = 1.0;
            break;
        case 4: // Chrome (H4 headlight bezel rings, mirror glass)
            albedo = float3(0.86, 0.88, 0.90);
            metallic = 0.98;
            roughness = 0.09;
            break;
        case 5: // Headlight Lens (H4 fluted glass + subtle warm-white glow!)
            albedo = float3(0.88, 0.90, 0.88);
            metallic = 0.15;
            roughness = 0.12;
            clearcoat = 1.0;
            clearcoatRough = 0.04;
            emissive = float3(1.0, 0.93, 0.78) * (frame.headlightsOn > 0.5 ? 2.4 : 0.06);
            break;
        case 6: // Amber Turn Signals
            albedo = float3(0.76, 0.24, 0.01);
            metallic = 0.05;
            roughness = 0.14;
            clearcoat = 0.9;
            emissive = float3(0.95, 0.34, 0.02) * (frame.headlightsOn > 0.5 ? 0.55 : 0.04);
            break;
        case 7: // Rear Crimson "PORSCHE" Reflector Bar
            albedo = float3(0.42, 0.014, 0.018);
            metallic = 0.12;
            roughness = 0.16;
            clearcoat = 0.9;
            emissive = float3(0.48, 0.02, 0.02) * (frame.headlightsOn > 0.5 ? 0.42 : 0.08);
            break;
        case 8: // Outer Rear Taillights / Brake Lights (brighten dynamically on braking!)
            albedo = float3(0.62, 0.018, 0.020);
            metallic = 0.08;
            roughness = 0.14;
            clearcoat = 0.95;
            emissive = float3(1.0, 0.05, 0.03) * (0.28 * frame.headlightsOn + 2.85 * frame.braking);
            break;
        case 9: // Fuchs Forged Silver (polished machined lip dish & petal spokes)
            albedo = float3(0.84, 0.85, 0.86);
            metallic = 0.95;
            roughness = 0.17;
            break;
        case 10: // Fuchs Satin Black Center Bowl & Hub
            albedo = float3(0.022, 0.023, 0.025);
            metallic = 0.28;
            roughness = 0.38;
            break;
        case 11: // Dark Interior Cabin
            albedo = float3(0.022, 0.024, 0.028);
            metallic = 0.0;
            roughness = 0.88;
            break;
        case 12: // Underbody & Inner Wheel Wells
            albedo = float3(0.010, 0.011, 0.012);
            metallic = 0.12;
            roughness = 0.90;
            break;
        case 13: // Stainless Exhaust Pipe
            albedo = float3(0.42, 0.40, 0.38);
            metallic = 0.88;
            roughness = 0.34;
            break;
        case 14: // Brake Rotor Disc
            albedo = float3(0.36, 0.37, 0.39);
            metallic = 0.84;
            roughness = 0.44;
            break;
        case 15: // Porsche Crest Gold
            albedo = float3(0.76, 0.56, 0.18);
            metallic = 0.92;
            roughness = 0.22;
            clearcoat = 0.8;
            break;
        case 16: // Rear License Plate (Obsidian dark graphite)
            albedo = float3(0.055, 0.068, 0.088);
            metallic = 0.25;
            roughness = 0.40;
            break;
        default:
            break;
    }

    // Subtle micro-metallic flake perturbation on automotive paint (cleaner & glossier in stylized look!)
    float3 N_flake = N;
    if (isPaint > 0.5 && metallic > 0.25 && frame.textureQuality > 0.55) {
        float flakeAmp = frame.stylizedLook > 0.5 ? 0.014 : 0.036;
        N_flake = flakeNormal(in.worldPos, N, 420.0, flakeAmp * metallic);
        // Richer velvet-like metallic angle shift
        float flop = pow(1.0 - max(dot(N, V), 0.0), 2.4);
        albedo = mix(albedo, albedo * float3(1.10, 1.13, 1.18) + float3(0.005), flop * 0.16 * metallic);
    }

    // Fine vulcanized satin sheen on rubber tires & bumper strips (no distracting grain)
    if (mid == 2) {
        float g = hash21(floor(in.worldPos.xz * 260.0 + in.worldPos.y * 190.0));
        roughness = clamp(roughness + (g - 0.5) * 0.025, 0.72, 0.88);
    }

    float ndv = max(dot(N, V), 0.001);
    float ndvF = max(dot(N_flake, V), 0.001);

    // Effective Ambient Occlusion (baked BVH ray-traced AO weighted by user intensity)
    float ao = 1.0;
    if (frame.aoEnabled > 0.5) {
        ao = mix(1.0, clamp(in.ao, 0.12, 1.0), clamp(frame.aoIntensity, 0.0, 1.0));
    }

    // Directional Key Light + Soft Fill Light
    float3 L = normalize(frame.keyLightDir);
    float3 H = normalize(L + V);
    float ndl = max(dot(N_flake, L), 0.0);
    float ndh = max(dot(N_flake, H), 0.0);
    float hdv = max(dot(H, V), 0.0);

    float shadow = 1.0;
    if (frame.shadowEnabled > 0.5) {
        float s = sampleShadowPCF(shadowMap, in.shadowCoord, max(dot(N, L), 0.0));
        shadow = mix(1.0, s, clamp(frame.shadowIntensity * 1.15, 0.0, 0.92));
    }

    // Base F0 (dielectric 0.04, conductor = albedo)
    float3 F0 = mix(float3(0.04), albedo, metallic);
    float3 F = F_Schlick(hdv, F0);
    float D = D_GGX(ndh, roughness);
    float G = G_SmithGGX(ndvF, max(ndl, 0.001), roughness);
    float3 spec = (D * G * F) / max(4.0 * ndvF * max(ndl, 0.001), 1e-4);
    float3 kD = (1.0 - F) * (1.0 - metallic);
    float3 keyRadiance = float3(2.35, 2.28, 2.18) * frame.lightingIntensity;
    float3 direct = (kD * albedo / 3.14159265 + spec) * keyRadiance * ndl * shadow;

    // Soft cool fill light (no shadow, prevents harsh pitch-black side panels)
    float3 L2 = normalize(float3(-0.72, 0.52, -0.45));
    float ndl2 = max(dot(N, L2), 0.0);
    direct += (kD * albedo / 3.14159265) * float3(0.62, 0.72, 0.88) * frame.lightingIntensity * ndl2 * 0.48;

    // Image-Based Lighting (HDR neutral studio cubemap + irradiance + split-sum BRDF)
    float3 R = reflect(-V, N_flake);
    float maxMip = float(max(1u, envCube.get_num_mip_levels()) - 1u);
    float3 prefilt = envCube.sample(sEnv, R, level(roughness * maxMip)).rgb;
    float3 irr = irrCube.sample(sEnv, N).rgb;
    float2 envBRDF = brdfLUT.sample(sLUT, float2(ndv, roughness)).rg;
    float3 F_ibl = F_SchlickRough(ndv, F0, roughness);
    float3 kD_ibl = (1.0 - F_ibl) * (1.0 - metallic);
    float3 iblDiffuse = kD_ibl * irr * albedo * 0.55 * frame.lightingIntensity;
    float3 iblSpec = prefilt * (F_ibl * envBRDF.x + envBRDF.y) * frame.reflectionQuality * frame.lightingIntensity * 0.78;

    // Specular occlusion (gentle, avoids dulling curved highlights)
    float specAO = mix(1.0, ao, 0.45);
    float3 color = direct + (iblDiffuse * ao) + (iblSpec * specAO) + emissive;

    // Dual-Lobe Automotive Clearcoat (IOR 1.50 -> F0 = 0.04, razor crisp glossy reflection over metallic base!)
    float ccWeight = clearcoat * clamp(frame.clearcoatIntensity, 0.0, 1.5);
    if (ccWeight > 0.01) {
        float ndvC = max(dot(N, V), 0.001);
        float ndlC = max(dot(N, L), 0.0);
        float ndhC = max(dot(N, H), 0.0);
        float ccF = 0.04 + 0.96 * pow(1.0 - ndvC, 5.0);
        float ccDirect = D_GGX(ndhC, clearcoatRough) * G_SmithGGX(ndvC, max(ndlC, 0.001), clearcoatRough) * ccF / max(4.0 * ndvC * max(ndlC, 0.001), 1e-4);
        float3 R_cc = reflect(-V, N);
        float3 ccEnv = envCube.sample(sEnv, R_cc, level(clearcoatRough * maxMip)).rgb;
        color += (ccDirect * keyRadiance * ndlC * shadow + ccEnv * ccF * 0.95 * frame.reflectionQuality * frame.lightingIntensity) * ccWeight * specAO;
    }

    // Dark, sleek tinted automotive glass (Fresnel IOR 1.52 + configurable dark smoke tint!)
    if (isGlass > 0.5) {
        float tint = clamp(frame.windowTint, 0.2, 1.0);
        float fresnel = 0.055 + 0.945 * pow(1.0 - ndv, 4.0);
        alpha = clamp(mix(0.45, 0.90, tint) + fresnel * 0.24, 0.42, 0.98);
        // Deep smoked obsidian-blue tint with crisp glossy sky band
        float3 tintBase = mix(float3(0.018, 0.032, 0.046), float3(0.006, 0.011, 0.018), tint);
        color = mix(tintBase, color * 0.72, clamp(fresnel * 0.85 + 0.16, 0.0, 0.88));
    }

    // Subtle playful cartoon/die-cast contrast punch (crisper highlights & richer shadows!)
    if (frame.stylizedLook > 0.5 && isGlass < 0.5) {
        color = color * (0.94 + 0.14 * smoothstep(0.18, 0.78, ndl));
    }

    // Output HDR linear premultiplied by alpha (composite over transparent backdrop cleanly!)
    return float4(color * alpha, alpha);
}

// ---------------------------------------------------------------------------
// 3. True Transparent Shadow Catcher + Analytical Tire Contact Shadows!
//    Outputs RGB = 0 (premultiplied black), Alpha = soft shadow only.
//    ZERO visible opaque ground plane or rectangular box!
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
    // Stay strictly grounded on Y = -0.002 even when the car performs a playful cartoon hop!
    float3 carCenter = (frame.carModel * float4(0, 0, 0, 1)).xyz;
    float3 carFwd = normalize(float3((frame.carModel * float4(1, 0, 0, 0)).x, 0.0, (frame.carModel * float4(1, 0, 0, 0)).z));
    float3 carRight = cross(float3(0, 1, 0), carFwd);
    float3 wp3 = float3(carCenter.x, -0.002, carCenter.z) + carFwd * (p.x * 3.8) + carRight * (p.y * 2.8);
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
    // Soften & slightly shrink grounded shadow as the car hops upward!
    float hopAtten = 1.0 / (1.0 + max(0.0, frame.hopHeight) * 1.15);

    // 1. Dynamic dark, rich, well-defined PCF shadow cast by the car body & wheels
    if (frame.shadowEnabled > 0.5 && frame.shadowIntensity > 0.01) {
        float lit = sampleShadowPCF(shadowMap, in.shadowCoord, 0.85);
        float crisp = smoothstep(0.08, 0.90, 1.0 - lit);
        shadowAlpha = max(shadowAlpha, crisp * frame.shadowIntensity * 0.92 * hopAtten);
    }

    // 2. Darker, richer, tighter under-body & individual tire contact shadows (charming miniature grounding!)
    if (frame.contactShadows > 0.5) {
        float4 wheels[4] = { frame.wheelPos0, frame.wheelPos1, frame.wheelPos2, frame.wheelPos3 };
        float tireContact = 0.0;
        float rScale = 1.0 + max(0.0, frame.hopHeight) * 0.22;
        for (int i = 0; i < 4; i++) {
            float d = length((in.worldPos.xz - wheels[i].xz) / (float2(0.36, 0.25) * rScale));
            tireContact = max(tireContact, exp(-d * d * 3.1) * 0.86);
        }
        float3 carCenter = (frame.carModel * float4(0, 0, 0, 1)).xyz;
        float3 carFwd = normalize(float3((frame.carModel * float4(1, 0, 0, 0)).x, 0.0, (frame.carModel * float4(1, 0, 0, 0)).z));
        float3 carRight = cross(float3(0, 1, 0), carFwd);
        float2 rel = in.worldPos.xz - carCenter.xz;
        float lx = dot(rel, carFwd.xz) / (2.18 * rScale);
        float lz = dot(rel, carRight.xz) / (0.86 * rScale);
        float dCar = length(float2(lx, lz));
        float belly = smoothstep(1.18, 0.30, dCar) * 0.62;
        shadowAlpha = max(shadowAlpha, max(tireContact, belly) * max(0.45, frame.shadowIntensity) * hopAtten);
    }

    // Fade gently at shadow plane border so no hard edge can ever appear
    shadowAlpha = clamp(shadowAlpha, 0.0, 0.86);
    if (shadowAlpha < 0.002) discard_fragment();
    return float4(0.0, 0.0, 0.0, shadowAlpha);
}

// ---------------------------------------------------------------------------
// 4. Exhaust Vapor Particle System (soft subtle alpha-dissipating puffs!)
// ---------------------------------------------------------------------------
struct ParticleInstance {
    float3 worldPos;
    float  size;
    float  alpha;
    float  seed;
};

struct ParticleVOut {
    float4 position [[position]];
    float2 uv;
    float  alpha;
    float  seed;
};

vertex ParticleVOut v_particle(uint vid [[vertex_id]],
                               uint iid [[instance_id]],
                               constant FrameUniforms &frame [[buffer(0)]],
                               const device ParticleInstance *parts [[buffer(1)]]) {
    float2 quad[6] = {
        float2(-1, -1), float2( 1, -1), float2( 1,  1),
        float2(-1, -1), float2( 1,  1), float2(-1,  1)
    };
    ParticleInstance p = parts[iid];
    float2 c = quad[vid];
    // Billboard right & up vectors derived from camera look direction
    float3 forward = normalize(-frame.cameraPos);
    float3 right = normalize(cross(float3(0, 1, 0), forward));
    float3 up = cross(forward, right);
    float3 wp = p.worldPos + (right * c.x + up * c.y) * p.size;

    ParticleVOut o;
    o.position = frame.viewProj * float4(wp, 1.0);
    o.uv = c * 0.5 + 0.5;
    o.alpha = p.alpha;
    o.seed = p.seed;
    return o;
}

fragment float4 f_particle(ParticleVOut in [[stage_in]]) {
    float2 d = in.uv - float2(0.5);
    float r = length(d) * 2.0;
    if (r >= 1.0) discard_fragment();
    // Soft wispy organic falloff (zero hard circle edge!)
    float noise = 0.78 + 0.22 * sin(in.uv.x * 11.0 + in.seed * 6.2) * cos(in.uv.y * 10.0 - in.seed * 4.7);
    float falloff = pow(1.0 - r, 2.2) * noise;
    float a = clamp(in.alpha * falloff, 0.0, 0.5);
    // Cool faint exhaust vapor tint (premultiplied alpha)
    float3 col = float3(0.76, 0.80, 0.86);
    return float4(col * a, a);
}

// ---------------------------------------------------------------------------
// 5. Fullscreen Post-Processing (SSAO + Bloom + Motion Blur + FXAA + ACES Tone Map)
// ---------------------------------------------------------------------------
struct PostVOut {
    float4 position [[position]];
    float2 uv;
};

vertex PostVOut v_fullscreen(uint vid [[vertex_id]]) {
    float2 pos[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    PostVOut o;
    o.position = float4(pos[vid], 0.0, 1.0);
    o.uv = float2(pos[vid].x * 0.5 + 0.5, 0.5 - pos[vid].y * 0.5);
    return o;
}

static inline float4 sampleHDRPremul(texture2d<float> tex, sampler s, float2 uv) {
    return tex.sample(s, clamp(uv, float2(0.001), float2(0.999)));
}

static inline float luma(float3 c) {
    return dot(c, float3(0.299, 0.587, 0.114));
}

fragment float4 f_post(PostVOut in [[stage_in]],
                       constant FrameUniforms &frame [[buffer(0)]],
                       texture2d<float> hdrTex [[texture(0)]],
                       depth2d<float> depthTex [[texture(1)]]) {
    constexpr sampler sLin(filter::linear, address::clamp_to_edge);
    float2 uv = in.uv;
    float2 tx = frame.invResolution;

    float4 src = sampleHDRPremul(hdrTex, sLin, uv);

    // Optional subtle velocity-based Motion Blur (only while moving & enabled!)
    if (frame.motionBlurEnabled > 0.5 && length(frame.carVelocityScreen) > 0.0005) {
        float2 vel = clamp(frame.carVelocityScreen, float2(-0.015), float2(0.015));
        float4 acc = src;
        for (int i = 1; i <= 3; i++) {
            float t = float(i) / 3.0;
            acc += sampleHDRPremul(hdrTex, sLin, uv - vel * t);
        }
        src = acc * 0.25;
    }

    // Optional FXAA lightweight anti-aliasing (preserves crisp edges & premultiplied alpha!)
    if (frame.aaMode > 0.5 && frame.aaMode < 1.5) {
        float4 nW = sampleHDRPremul(hdrTex, sLin, uv + float2(-tx.x, -tx.y));
        float4 nE = sampleHDRPremul(hdrTex, sLin, uv + float2( tx.x, -tx.y));
        float4 sW = sampleHDRPremul(hdrTex, sLin, uv + float2(-tx.x,  tx.y));
        float4 sE = sampleHDRPremul(hdrTex, sLin, uv + float2( tx.x,  tx.y));
        float lM = luma(src.rgb) + src.a * 0.25;
        float lNW = luma(nW.rgb) + nW.a * 0.25;
        float lNE = luma(nE.rgb) + nE.a * 0.25;
        float lSW = luma(sW.rgb) + sW.a * 0.25;
        float lSE = luma(sE.rgb) + sE.a * 0.25;
        float lMin = min(lM, min(min(lNW, lNE), min(lSW, lSE)));
        float lMax = max(lM, max(max(lNW, lNE), max(lSW, lSE)));
        if ((lMax - lMin) > 0.045) {
            float2 dir = float2(-((lNW + lNE) - (lSW + lSE)), (lNW + lSW) - (lNE + lSE));
            float dirReduce = max((lNW + lNE + lSW + lSE) * 0.03125, 0.0078125);
            float rcp = 1.0 / (min(abs(dir.x), abs(dir.y)) + dirReduce);
            dir = clamp(dir * rcp, float2(-4.0), float2(4.0)) * tx;
            float4 a = 0.5 * (sampleHDRPremul(hdrTex, sLin, uv + dir * -0.1667) + sampleHDRPremul(hdrTex, sLin, uv + dir * 0.1667));
            float4 b = a * 0.5 + 0.25 * (sampleHDRPremul(hdrTex, sLin, uv + dir * -0.5) + sampleHDRPremul(hdrTex, sLin, uv + dir * 0.5));
            float lB = luma(b.rgb) + b.a * 0.25;
            src = (lB < lMin || lB > lMax) ? a : b;
        }
    }

    // Optional Screen-Space Ambient Occlusion (gentle local depth crevice darkening on Ultra!)
    float ssaoFactor = 1.0;
    if (frame.ssaoEnabled > 0.5 && src.a > 0.2 && frame.aoEnabled > 0.5) {
        constexpr sampler sPt(filter::nearest, address::clamp_to_edge);
        float dCenter = depthTex.sample(sPt, uv);
        if (dCenter < 0.9999) {
            float occ = 0.0;
            float2 offs[8] = {
                float2(1, 0), float2(-1, 0), float2(0, 1), float2(0, -1),
                float2(0.7, 0.7), float2(-0.7, 0.7), float2(0.7, -0.7), float2(-0.7, -0.7)
            };
            float rad = 3.5;
            for (int i = 0; i < 8; i++) {
                float ds = depthTex.sample(sPt, clamp(uv + offs[i] * tx * rad, float2(0.001), float2(0.999)));
                float diff = dCenter - ds;
                if (diff > 0.0005 && diff < 0.035) {
                    occ += 1.0;
                }
            }
            ssaoFactor = 1.0 - clamp((occ / 8.0) * 0.34 * frame.aoIntensity, 0.0, 0.35);
        }
    }

    // Optional subtle thresholded Bloom around H4 headlights & brake lights
    float3 bloom = float3(0.0);
    if (frame.bloomEnabled > 0.5) {
        float2 boffs[8] = {
            float2(2, 0), float2(-2, 0), float2(0, 2), float2(0, -2),
            float2(3.5, 3.5), float2(-3.5, 3.5), float2(3.5, -3.5), float2(-3.5, -3.5)
        };
        for (int i = 0; i < 8; i++) {
            float3 sc = sampleHDRPremul(hdrTex, sLin, uv + boffs[i] * tx).rgb;
            float br = max(sc.r, max(sc.g, sc.b));
            if (br > 1.05) {
                bloom += sc * ((br - 1.05) / max(br, 1e-4));
            }
        }
        bloom *= (0.14 / 8.0);
    }

    float a = clamp(src.a, 0.0, 1.0);
    if (a < 0.001 && max(bloom.r, max(bloom.g, bloom.b)) < 0.002) {
        return float4(0.0);
    }

    // Un-premultiply before exposure & ACES tone mapping so ZERO dark/white transparency halos ever appear!
    float3 colHDR = (a > 0.001 ? (src.rgb / a) : float3(0.0)) * ssaoFactor;
    float expMult = exp2(frame.exposure);
    colHDR = colHDR * expMult + bloom * expMult;
    float3 mapped = linearToSRGB(acesToneMap(colHDR));

    // Include faint bloom alpha glow if enabled
    float outA = max(a, clamp(max(bloom.r, max(bloom.g, bloom.b)) * 0.45, 0.0, 0.35));
    return float4(mapped * outA, outA);
}

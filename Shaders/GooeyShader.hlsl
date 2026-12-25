cbuffer constValues : register(b0)
{
    float time;
    float unused1;
    float unused2;
    float unused3;
    float4 defaultColor;
    float4 themeColor;
};

// Define a strength for AdjustDarkLightLevels before including PostProcess
#define ADJUST_DARKLIGHT_LEVELS_STRENGTH 2
#include "PostProcess.hlsli"

struct VS_INPUT
{
    float4 vPosition : POSITION;
};


struct VS_OUTPUT
{
    float4  vPosition : SV_POSITION;
};

VS_OUTPUT VS(const VS_INPUT v)
{
    VS_OUTPUT o;
    o.vPosition = v.vPosition;
    return o;
}



uniform sampler2D samp2D;

float4 mod289(float4 x)
{
    return x - floor(x * (1.0 / 289.0)) * 289.0;
}
float4 perm(float4 x)
{
    return mod289(((x * 34.0) + 1.0) * x);
}

float generateNoise(float2 pin)
{
    float3 p = pin.xyy;
    float3 a = floor(p);
    float3 d = p - a;
    d = d * d * (3.0 - 2.0 * d);

    float4 b = a.xxyy + float4(0.0, 1.0, 0.0, 1.0);
    float4 k1 = perm(b.xyxy);
    float4 k2 = perm(k1.xyxy + b.zzww);

    float4 c = k2 + a.zzzz;
    float4 k3 = perm(c);
    float4 k4 = perm(c + 1.0);

    float4 o1 = frac(k3 * (1.0 / 41.0));
    float4 o2 = frac(k4 * (1.0 / 41.0));

    float4 o3 = o2 * d.z + o1 * (1.0 - d.z);
    float2 o4 = o3.yw * d.x + o3.xz * (1.0 - d.x);

    return o4.y * d.y + o4.x * (1.0 - d.y);
}

float getNoise(float2 pos)
{
    float val = generateNoise(pos);
    return min(val, 1.0f);
}

#define MainDisplacementScale 300.0
#define MainMovementAmount 5.0
#define MainMovementSpeed 8.5
#define MainDisplacementAmount 4.0
#define MainAlphacutoff 0.58

#define MainDarkening 0.8

#define MainAALerpDist 0.75

#define SecondaryDisplacementScale 300.0
#define SecondaryMovementAmount 5.0
#define SecondaryMovementSpeed 8.5
#define SecondaryDisplacementAmount 4.0
#define SecondaryAlphacutoff 0.82

#define SecondaryAALerpDist 0.9

float4 PS

(VS_OUTPUT input) :
    SV_Target
{

    //Generating the Main overlay map

    float2 MainDisplacementPos =
    {
        ((input.vPosition.x)) / MainDisplacementScale,
        ((input.vPosition.y - input.vPosition.x / 2) + time * MainMovementSpeed) / MainDisplacementScale
    };
    float MainDisplacementNoise = getNoise(MainDisplacementPos);

    float2 MainPos =
    {
        ((input.vPosition.x)) / MainDisplacementScale + MainDisplacementAmount * MainDisplacementNoise,
        (((input.vPosition.y - input.vPosition.x / 2) - time * MainMovementSpeed) / MainDisplacementScale + MainDisplacementAmount * MainDisplacementNoise)

    };
    float MainResult = getNoise(MainPos - float2(0, time * MainMovementSpeed / MainDisplacementScale));

    if (MainResult < MainAlphacutoff)
    {
        float PercentToLerp = (MainResult - (MainAlphacutoff * MainAALerpDist)) / (MainAlphacutoff * (1 - MainAALerpDist));
        MainResult = lerp(MainResult * 0.1f, MainResult, clamp(PercentToLerp, 0, 1));
    }

    // Darken the Main layer

    MainResult *= MainDarkening;

    // Getting the secondary overlay map (the highlights)
    float2 SecondaryDisplacementPos =
    {
        ((input.vPosition.x)) / SecondaryDisplacementScale,
        ((input.vPosition.y - input.vPosition.x / 2) + time * SecondaryMovementSpeed) / SecondaryDisplacementScale
    };
    float SecondaryDisplacementNoise = getNoise(SecondaryDisplacementPos);
    float2 SecondaryPos =
    {
        ((input.vPosition.x)) / SecondaryDisplacementScale + SecondaryDisplacementAmount * SecondaryDisplacementNoise,
        (((input.vPosition.y - input.vPosition.x / 2) - time * SecondaryMovementSpeed) / SecondaryDisplacementScale + SecondaryDisplacementAmount * SecondaryDisplacementNoise)
    };
    float SecondaryResult = getNoise(SecondaryPos - float2(0, time * MainMovementSpeed / MainDisplacementScale));

    if (SecondaryResult < SecondaryAlphacutoff)
    {
        float PercentToLerp = (SecondaryResult - (SecondaryAlphacutoff * SecondaryAALerpDist)) / (SecondaryAlphacutoff * (1 - SecondaryAALerpDist));
        SecondaryResult = lerp(SecondaryResult * 0.1f, SecondaryResult, clamp(PercentToLerp, 0, 1));
    }


    float finalout = MainResult + SecondaryResult;

    float3 col = { finalout, finalout, finalout };
    float3 userColor = defaultColor.rgb;

    const float2 res = { 1920.0f, 1080.0f };
    // offset the UVs to be centered on the current tile...
    float2 uv = float2(input.vPosition.x / res.x, 1.0 - (input.vPosition.y / res.y)) - float2(0.15, 0.58333);
    // correct for aspect ratio
    uv.x *= 1.7778;
    //Tint to user color
    col *= lerp(float3(0.1, 0.1, 0.1), userColor, saturate(exp2(saturate(1.0 - length(uv)))));

    // Post process the scene's dark/light levels
    float3 scenePostProcessed = AdjustDarkLightLevels(col, userColor, userColor);

    // Output the color
     return float4(scenePostProcessed, 1.0f);
}
cbuffer constValues : register(b0)
{
    float time;
    float unused1;
    float unused2;
    float unused3;
    float4 defaultColor;
    float4 themeColor;
};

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

#define PI 3.14159
#define HALF_PI 1.5708

// from https://www.iquilezles.org/www/articles/smin/smin.htm
float smin(float a, float b, float k)
{
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * (1.0 / 4.0);
}

float wave(float2 p)
{
    float d = smoothstep(0.01, 1.778, length(p));
    float h = sin(36. * d - time ) / ( 2.+d * d);
    h *= sin(12. * d - time - saturate( 1.0 - d)) / (2. + d * d);
    return 2.*h;
}

float3 height_to_normal(float2 p)
{
    const float2 o = { 0.005, -0.005 };

    float3 nrm;
    nrm.x = wave(p + o.xyy);
    nrm.y = wave(p + o.yxx);
    nrm.z = sqrt(1.0 - nrm.x * nrm.x - nrm.y * nrm.y);
    return nrm;
}

float rand(float2 co)
{
    return frac(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
}

// this effect needs more randomisation - pulses of ripples, animated lights etc.
float4 PS(VS_OUTPUT input) : SV_Target
{
    const float2 res = { 1920.0f, 1080.0f };
    const float2 ctr = { 960.f, 540.f };

    float2 p = input.vPosition;

    // offset the UVs to be centered on the current tile...
    float2 uv = float2(input.vPosition.x / res.x, 1.0 - (input.vPosition.y / res.y)) -float2(0.15, 0.58333);

    // correct for aspect ratio
    uv.x *= 1.7778;
    
    float3 lightDir = normalize( float3( 0.8f, -0.8f, 1.0f) );

    float3 nrm = height_to_normal(uv );
    
    // half lambert shading, 
    float3 col =  pow( dot(nrm, lightDir) * 0.5 + 0.5, 10. ) * 20. ;

    // tonemap the lighting
    col = col / (col + 1);

    // colored based on accent 
    col *= lerp( float3( 0.1, 0.1, 0.1 ),  defaultColor.rgb * 0.8, saturate(exp2(saturate( 1.0 - length(uv) ))) );
    // col *= lerp(defaultColor.rgb*.3, defaultColor.rgb, saturate(1.0 - length(uv+.5)) );

    // bg with vignette - should use theme for light or dark bg
    col *= (1.0 - length(ctr - p) / res.x);

    float noise = (rand(input.vPosition.xy) / 25.0) + 0.98;

    return float4(col * noise, 1.0f);
}

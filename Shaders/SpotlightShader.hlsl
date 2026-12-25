cbuffer constValues : register(b0)
{
    float time;
    float unused1;
    float unused2;
    float unused3;
    float4 spotlightColors[3];
};

#define PI 3.14159
#define HALF_PI 1.5708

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

float GetSpotlightDistance(float2 position, VS_OUTPUT input)
{
    float distX = position[0] - input.vPosition.x;
    float distY = position[1] - input.vPosition.y;
    return sqrt(distX * distX + distY * distY);
}

float rand(float2 co) {
    return frac(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
}

float4 PS(VS_OUTPUT input) : SV_Target
{
    float2 spotlight1Pos = float2(960.0 + (sin(time / 4) * 400), 50.0 + (cos(time / 3) * 200));
    float spotlight1Dist = GetSpotlightDistance(spotlight1Pos, input);

    float2 spotlight2Pos = float2((sin(time / 10) * 700), 700 + (cos(time / 7) * 50));
    float spotlight2Dist = GetSpotlightDistance(spotlight2Pos, input);

    float2 spotlight3Pos = spotlight2Pos; //  float2(1960.0 - (sin(time / 8) * 200), 700 + (cos(time / 4) * 50));
    spotlight3Pos.x += 1920;
    float spotlight3Dist = GetSpotlightDistance(spotlight3Pos, input);
    
    float val1 = 0;
    float val2 = 0;
    float val3 = 0;

    if (spotlight1Dist < 1200.)
    {
        val1 = (1.0 - spotlight1Dist / 1200.0);
    }

    if (spotlight2Dist < 960.)
    {
        val2 = (1.0 - spotlight2Dist / 960.0);
    }

    if (spotlight3Dist < 960.)
    {
        val3 = (1.0 - spotlight3Dist / 960.0);
    }

    float yBlend = input.vPosition.y / 620.0;
    yBlend = min(yBlend, 1.);

    float finalVal = (val3 + val2)  *0.8;
    finalVal = lerp(val1, finalVal, yBlend);
    finalVal = min(finalVal, 1.);

    float4 final;

    if (finalVal > 0.5)
    {
        final = lerp(spotlightColors[1], spotlightColors[0], (finalVal - 0.5) * 2.);
    }
    else
    {
        final = lerp(spotlightColors[2] * 0.7, spotlightColors[1], finalVal * 2.);
    }

    float noise = (rand(input.vPosition.xy) / 20.0) + 0.975;
    return final * noise;
}

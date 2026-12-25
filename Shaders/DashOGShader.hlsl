cbuffer constValues : register(b0)
{
    float time;
    float unused1;
    float unused2;
    float unused3;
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

#define PI 3.14159265

// 2D random from https://thebookofshaders.com/10/
float random(float2 st) {
    return frac(sin(dot(st.xy, float2(12.9898f, 78.233f))) * 43758.5453123f);
}

float2 rotate(float2 position, float theta)
{
    float2x2 m = { cos(theta), -sin(theta), sin(theta), cos(theta) };
    return mul( position, m );
}

float dLine(float2 a, float2 b, float2 p)
{
    float2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.);
    return length(pa - ba * h);
}

float drawLine(float2 a, float2 b, float2 uv, float2 blurFactor) {
    float d = dLine(a, b, uv);
    return smoothstep(blurFactor[0], blurFactor[1], d);
}

float Tile(float2 st, float2 blurFactor) {
    const float2 pnts[11] = {
        float2(-.5, -.5),
        float2(-.5, .5),
        float2(.5, .5),
        float2(.5, -.5),

        float2(0.16667, 0.16667),
        float2(-0.16667, -0.16667),

        float2(0., 0.),

        float2(0., 0.5),
        float2(0.5, 0.),
        float2(0., -.5),
        float2(-.5, 0.)
    };

    float2 id = floor(st);
    st = frac(st) - .5;

    float m = 0.;

    // box outline
    m = max(m, drawLine(pnts[0], pnts[1], st, blurFactor));
    m = max(m, drawLine(pnts[1], pnts[2], st, blurFactor));
    m = max(m, drawLine(pnts[2], pnts[3], st, blurFactor));
    m = max(m, drawLine(pnts[3], pnts[0], st, blurFactor));

    // diagonal
    m = max(m, drawLine(pnts[1], pnts[3], st, blurFactor));

    // upper subdiv
    m = max(m, drawLine(pnts[6], pnts[4], st, blurFactor));
    m = max(m, drawLine(pnts[4], pnts[7], st, blurFactor));
    m = max(m, drawLine(pnts[4], pnts[8], st, blurFactor));

    // lower subdiv
    m = max(m, drawLine(pnts[6], pnts[5], st, blurFactor));
    m = max(m, drawLine(pnts[5], pnts[9], st, blurFactor));
    m = max(m, drawLine(pnts[5], pnts[10], st, blurFactor));

    return m;
}

float hit_sphere(float3 center, float radius, float3 rayOrigin, float3 rayDir) {
    float3 oc = rayOrigin - center;
    float a = dot(rayDir, rayDir);
    float b = 2.0 * dot(oc, rayDir);
    float c = dot(oc, oc) - radius * radius;
    float discriminant = b * b - 4 * a * c;
    if (discriminant < 0) {
        return -1.0;
    }
    else {
        return (-b + sqrt(discriminant)) / (2.0 * a);
    }
}

float4 PS(VS_OUTPUT input) : SV_Target
{
    float ringOpacity = 0;
    float ringOpacity2 = 0;
    float blobOpacity = 0;
    float4 blobColor = float4(0, 0, 0, 0);
    float4 ringColor = float4(0, 0, 0, 0);
    float4 ringColor2 = float4(0, 0, 0, 0);

    if (input.vPosition.x > 650 &&
        input.vPosition.x < 1250 &&
        input.vPosition.y > 150 &&
        input.vPosition.y < 750)
    {
        const float2 circPoints = { 960.0f, 440.0f };
        const float sepDistance = 140.0f;

        float distTotal = 0;

        float distCent = distance(input.vPosition.xy, circPoints);
        if (distCent < sepDistance)
        {
            distTotal = (sepDistance - distCent) / sepDistance;
        }

        int flucPoints = 30; // Old value: 20
        float flucRadius = 100; // Old value: 140
        float flucDistance = 35;
        for (int i = 0; i < flucPoints && distTotal < 1.0f; ++i)
        {
            float2 changePoint = float2(0, (sin(time + (6 * random(float2(0, i)))) - 1.0) * flucDistance);
            float distCirc = distance(input.vPosition.xy, float2(960.0f, 440.0f) + rotate(float2(0, sepDistance) + changePoint, i * (PI * 2. / flucPoints)));
            if (distCirc < flucRadius)
            {
                distTotal += (flucRadius - distCirc) / flucRadius;
            }
        }

        if (distTotal > 0)
        {
            float distShading = distance(input.vPosition.xy, float2(960.0f + (sin(time) * 40), 440.0f + (cos(time * 1.2) * 40)));

            const float4 BlobCenterColor = float4(0.784313, 1.0, 0, 1);
            const float4 BlobOuterColor = float4(0.1843, 0.9686, 0, 1) * 0.8;
            distTotal = saturate(distTotal);
            float centerPerc = (260 - distShading) / 260.;
            blobOpacity = distTotal;
            blobColor = lerp(BlobOuterColor, BlobCenterColor, centerPerc);
            if (distTotal < 0.5)
            {
                blobColor *= (distTotal / 0.5);
            }
        }

        // outer ring check
        if (distCent > 205 && distCent < 295)
        {
            float angle = acos(dot(normalize(float2(input.vPosition.xy - float2(960.0f, 440.f))), float2(0, 1)));

            float continuousAngle = angle;
            if (input.vPosition.x < 960.0f)
            {
                continuousAngle = PI + (PI - angle);
            }

            float edgeVal = (1. - abs(distCent - 250) / 45.);
            float edgeGrad = (295 - distCent) / 90.;
            float fluctuation = (cos(continuousAngle + (time / 6.)) + 2) * 3.5;
            float ringVal = edgeVal * ((sin(angle + (edgeGrad * fluctuation) + (time / 1.)) + 0.6) / 1.6);
            ringColor = float4(0.1843 * 0.4, 0.9686 * 0.4, 0, 1);
            ringOpacity = ringVal * 1.0; // 0.6;

            if (distCent > 235 && distCent < 265)
            {
                edgeVal = (1. - abs(distCent - 250) / 15.);
                edgeGrad = (265 - distCent) / 30.;
                fluctuation = (cos(continuousAngle + (time / -10.)) + 2) * 4;
                ringVal = edgeVal * ((sin(angle + (edgeGrad * fluctuation) + (time / 1.)) + 0.6) / 1.6);
                ringColor2 = float4(0.1843 * 0.4, 0.9686 * 0.4, 0, 1);
                ringOpacity2 = ringVal * 1.0; // 0.6;
            }
        }
    }

    float2 uv = (input.vPosition.xy / float2(1920.0, 1080.0)) - 0.5;
    float ratio = 16.0 / 9.0;

    // Calculate background sphere 
    float3 origin = float3(0, 0, -0.8);
    float3 sphereDir = normalize(float3(uv * float2(ratio, 1.2) * 0.4, 0.5));
    float3 sphereOrigin = float3(0, 0, 0);
    float sphereRadius = 1.0;

    float dist = hit_sphere(sphereOrigin, sphereRadius, origin, sphereDir);
    float3 hitPoint = origin + (dist * sphereDir);

    float theta = -1 * atan2(hitPoint.z, hitPoint.x) - time / 60.;
    float phi = acos(hitPoint.y);

    // Map the theta and phi to the UV coordiates for the tiled texture
    float2 texPt = float2(theta / (2 * PI), (phi / PI) * 0.6);

    // Blur factor blurs the edges of the sphere
    float blurFactor = 1 - smoothstep(0.4, 0.7, hitPoint.z);
    float2 blurValues = float2(lerp(.013, 0.053, blurFactor), lerp(-0.04, 0.001, 1 - blurFactor));

    float3 lines = Tile(texPt * 40, blurValues) * float3(0.256, 0.778, 0.027);

    float vignetteLines = saturate(smoothstep(0.48, 1, (1 - hitPoint.z) + 0.43));
    float vignette = saturate(smoothstep(0.55, 0.6, (1 - hitPoint.z) + 0.4));

    float3 bg = float3(0.0588, 0.1882, 0.0784) * 2.0;
    bg = lerp(bg * .3, bg * 0.8, vignetteLines);

    float3 col = bg + (lines * 0.45 * vignetteLines);
    float4 final = float4(col, 1.0f);

    if (ringOpacity > 0)
    {
        final = (ringColor * ringOpacity) + ((1 - ringOpacity) * final);
    }

    if (ringOpacity2 > 0)
    {
        final = (ringColor2 * ringOpacity2) + ((1 - ringOpacity2) * final);
    }

    if (blobOpacity > 0)
    {
        final = (blobColor * blobOpacity) + ((1 - blobOpacity) * final);
    }

    return final;
}

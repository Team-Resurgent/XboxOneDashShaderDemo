struct EffectData
{
    uint type;
    float startTime;
    float duration;
    float data1;
    float4 dataFloats[5];
};

cbuffer constValues : register(b0)
{
    float time;
    float unused1;
    float unused2;
    float unused3;
    EffectData effects[8];
};

Texture2D<float4> bgData : register (t0);
Texture2D<float4> extra1Data : register (t1);
Texture2D<float4> extra2Data : register (t2);
Texture2D<float4> extra3Data : register (t3);
Texture2D<float4> extra4Data : register (t4);
Texture2D<float4> extra5Data : register (t5);
Texture2D<float4> extra6Data : register (t6);
Texture2D<float4> extra7Data : register (t7);
Texture2D<float4> extra8Data : register (t8);
Texture2D<float4> rippleNormalMap : register (t9);

SamplerState samLinear : register(s0);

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

float GetAnimationPercentFromCurve(float animPercent, float animationCurve)
{
    if (animationCurve == 0 || // Smoothstep
        animationCurve == 1) // Smoothstep with Bezier mid point
    {
        return smoothstep(0, 1, animPercent);
    }
    else if (animationCurve == 3) // Cubic ease in
    {
        return 1.0 - pow(1.0 - animPercent, 3);
    }
    else if (animationCurve == 4) // Cubic ease in
    {
        return pow(animPercent, 3);
    }
    
    // Default to linear
    return animPercent;
}

float2 GetImagePosition(float animPercent, float animationCurve, float2 startPoint, float2 endPoint, float2 bezierMidPoint)
{
    if (animationCurve == 1) // Smoothstep with Bezier mid point
    {
        return bezierMidPoint + pow(1 - animPercent, 2) * (startPoint - bezierMidPoint) + animPercent * animPercent * (endPoint - bezierMidPoint);
    }

    // all others are already caclulated in the animation percentage 
    return lerp(startPoint, endPoint, animPercent);
}

float ease_out_cubic(float x) {
    float t = x; float b = 0; float c = 1; float d = 1;
    return c * ((t = t / d - 1) * t * t + 1) + b;
}

float ease_out_sine(float x) {
    float t = x; float b = 0; float c = 1; float d = 1;
    return c * sin(t / d * (3.14159265359 / 2)) + b;
}

float2 rotate(float2 v, float a) {
    float s = sin(a);
    float c = cos(a);
    float2x2 m = float2x2(c, -s, s, c);
    return mul(m, v);
}

float4 GetEffectData(float2 inputPos, float4 finalData, EffectData effectData)
{
    if (effectData.type == 1 || effectData.type == 4)
    {
        // For now assume animation curve is smoothstep
        float animPercent = (time - effectData.startTime) / effectData.duration;
        if (animPercent > 1.0)
        {
            // return without modifying anything if the animation is complete
            return finalData;
        }

        // Get progress
        animPercent = GetAnimationPercentFromCurve(animPercent, effectData.data1);

        // Effect type image
        float2 imagePos = GetImagePosition(animPercent, effectData.data1, effectData.dataFloats[0].xy, effectData.dataFloats[0].zw, effectData.dataFloats[2].xy);

        float2 imageSize = effectData.dataFloats[1].xy;

        // Check for scaling
        float scale = 1.0;
        if (effectData.dataFloats[4][0] != 1.0 || effectData.dataFloats[4][1] != 1.0)
        {
            // This image contains scaling
            scale = lerp(effectData.dataFloats[4][0], effectData.dataFloats[4][1], animPercent);

            // Shift the position of the scaled image to center the results in the authored coordinates
            imagePos += ((1.0 - scale) / 2.0) * imageSize;

            imageSize *= scale;
        }

        // Check for rotation
        if (effectData.dataFloats[4][2] != 0 || effectData.dataFloats[4][3] != 0)
        {
            float rotation = lerp(effectData.dataFloats[4][2], effectData.dataFloats[4][3], animPercent);
            float2 anchor = imageSize / 2.0;
            inputPos = rotate(inputPos - anchor - imagePos, rotation) + anchor + imagePos;
        }

        if (inputPos.x >= imagePos.x && inputPos.x - imagePos.x < imageSize.x &&
            inputPos.y >= imagePos.y && inputPos.y - imagePos.y < imageSize.y)
        {
            imagePos = (inputPos - imagePos) / imageSize;
            float4 result;
            if (effectData.type == 4)
            {
                // adjust sampling for sprite sheet cells
                float cellCount = effectData.dataFloats[2][2];
                float celCols = effectData.dataFloats[2][3];
                float celRows = floor((cellCount - 1) / celCols) + 1;
                float cellIndex = floor((time - effectData.startTime) / effectData.dataFloats[1][3]) % cellCount;
                
                imagePos /= float2(celCols, celRows);
                imagePos.x += floor(cellIndex % celCols) * (1. / celCols);
                imagePos.y += floor(cellIndex / celCols) * (1. / celRows);
            }

            switch (effectData.dataFloats[1][2])
            {
            case 0:
                result = extra1Data.Sample(samLinear, imagePos);
                break;
            case 1:
                result = extra2Data.Sample(samLinear, imagePos);
                break;
            case 2:
                result = extra3Data.Sample(samLinear, imagePos);
                break;
            case 3:
                result = extra4Data.Sample(samLinear, imagePos);
                break;
            case 4:
                result = extra5Data.Sample(samLinear, imagePos);
                break;
            case 5:
                result = extra6Data.Sample(samLinear, imagePos);
                break;
            case 6:
                result = extra7Data.Sample(samLinear, imagePos);
                break;
            default:
            case 7:
                result = extra8Data.Sample(samLinear, imagePos);
                break;
            }

            float opacity = result[3];
            float opacityType = effectData.dataFloats[3][0];
            if (opacityType != 0)
            {
                float animPercent = (time - effectData.startTime) / effectData.duration;

                if (opacityType == 1) // Fade In
                {
                    if (animPercent < effectData.dataFloats[3][1])
                    {
                        opacity *= 1.0 - ((effectData.dataFloats[3][1] - animPercent) / effectData.dataFloats[3][1]);
                    }
                }
                else if (opacityType == 2) // Fade Out
                {
                    if (animPercent > (1.0 - effectData.dataFloats[3][1]))
                    {
                        opacity *= 1.0 - ((animPercent - 1.0 + effectData.dataFloats[3][1]) / effectData.dataFloats[3][1]);
                    }
                }
                else if (opacityType == 3) // Fade In/Out
                {
                    if (animPercent < 0.5)
                    {
                        if (animPercent < effectData.dataFloats[3][1])
                        {
                            opacity *= 1.0 - ((effectData.dataFloats[3][1] - animPercent) / effectData.dataFloats[3][1]);
                        }
                    }
                    else
                    {
                        if (animPercent > (1.0 - effectData.dataFloats[3][1]))
                        {
                            opacity *= 1.0 - ((animPercent - 1.0 + effectData.dataFloats[3][1]) / effectData.dataFloats[3][1]);
                        }
                    }
                }
                else if (opacityType == 4) // Fade Out/In
                {
                    if (animPercent < 0.5)
                    {
                        if (animPercent < effectData.dataFloats[3][1])
                        {
                            opacity *= (effectData.dataFloats[3][1] - animPercent) / effectData.dataFloats[3][1];
                        }
                        else
                        {
                            opacity = 0;
                        }
                    }
                    else
                    {
                        if (animPercent > (1.0 - effectData.dataFloats[3][1]))
                        {
                            opacity *= (animPercent - (1.0 - effectData.dataFloats[3][1])) / effectData.dataFloats[3][1];
                        }
                        else
                        {
                            opacity = 0;
                        }
                    }
                }
            }
            
            if (opacity != 1.0)
            {
                return lerp(finalData, result, opacity);
            }
            return result;
        }
    }
    else if (effectData.type == 2)
    {
        // flare effect
        float2 flareOrigin = effectData.dataFloats[0].xy;
        float flareEndPosY = effectData.dataFloats[0].z;
        float flareDuration = effectData.duration;
        float flareStartTime = effectData.startTime;
        float flareWidth = effectData.data1;
        float flareLength = effectData.dataFloats[1].x;

        float flareDistFromOriginY = flareOrigin.y - inputPos.y;
        if (flareDistFromOriginY > 0)
        {
            float flareDistX = abs(inputPos.x - flareOrigin.x);
            if (flareDistX < flareWidth)
            {
                float flareTimeline = (time - flareStartTime) / flareDuration;
                if (flareTimeline < 1.)
                {
                    flareTimeline = ease_out_cubic(flareTimeline);

                    float flareTargetY = flareOrigin.y - ((flareOrigin.y - flareEndPosY) * flareTimeline);
                    float flarePercent = 0;
                    float flareDistY = inputPos.y - flareTargetY;

                    if (abs(flareDistY) < flareWidth)
                    {
                        float flareHeadDist = distance(inputPos, float2(flareOrigin.x, flareTargetY));
                        flarePercent = 1.0 - (flareHeadDist / flareWidth);
                        flarePercent *= 0.8;
                    }

                    if (flareDistY > 0 && flareDistY < flareLength)
                    {
                        if (flareTimeline > 0.85)
                        {
                            flareDistY += flareDistY * ((flareTimeline - 0.85) / 0.15);
                            flareDistY = min(flareLength, flareDistY);
                        }

                        float flareFadePercent = 1. - (flareDistY / flareLength);
                        float flareTrailPercent = flareFadePercent * (1. - (flareDistX / flareWidth));

                        flareTrailPercent *= flareTrailPercent;

                        flarePercent = max(flarePercent, flareTrailPercent);
                    }

                    if (flareDistFromOriginY < 5)
                    {
                        // fade out bottom to not look sharp
                        flarePercent *= (flareDistFromOriginY / 5.);
                    }

                    // Fade out at the end of the animation
                    if (flareTimeline > 0.95)
                    {
                        flarePercent *= (1. - ((flareTimeline - 0.95) / 0.05));
                    }

                    if (flarePercent > 0)
                    {
                        finalData = lerp(finalData, float4(effectData.dataFloats[1].yzw, 1), flarePercent * flarePercent);
                    }
                }
            }
        }
    }
    else if (effectData.type == 3)
    {
        float2 areaCenter = effectData.dataFloats[0].xy;
        float2 areaRadius = effectData.dataFloats[0].zw;
        float maxRadius = max(areaRadius.x, areaRadius.y);

        float rotation = effectData.data1;
        float2 rotPos = rotate(inputPos - areaCenter, rotation);

        float2 centerDist = pow(rotPos, 2) / (areaRadius * areaRadius);
        float finalLoc = centerDist.x + centerDist.y;
        if (finalLoc <= 1)
        {
            float distotionStrength = effectData.dataFloats[1].x;
            float animationSpeed = effectData.dataFloats[1].y;

            float2 coordsRotated = float2(inputPos.x / 1920., inputPos.y / 1080.);
            float2 coordsRotated2 = coordsRotated * 1.333;
            float4 texCoordRipple;
            texCoordRipple.xy = fmod(coordsRotated + time * animationSpeed, 1.0);
            texCoordRipple.zw = fmod(coordsRotated2 - time * animationSpeed, 1.0);


            float3 n1 = rippleNormalMap.Sample(samLinear, float2(texCoordRipple.xy)).xyz * 2 - 1;
            float3 n2 = rippleNormalMap.Sample(samLinear, float2(texCoordRipple.zw)).xyz * 2 - 1;
            float3 normal = normalize(float3(n1.xy + n2.xy, n1.z));

            float edgeStrength = 1;
            float edgeBlendingVal = effectData.dataFloats[1].z;
            float edgeVal = 1.0 - finalLoc;
            if (edgeVal < edgeBlendingVal)
            {
                edgeStrength = edgeVal / edgeBlendingVal;
            }

            float2 texCoord = float2(inputPos.x / 1920., inputPos.y / 1080.);
            texCoord += normal.xy * distotionStrength * edgeStrength;
            finalData = bgData.Sample(samLinear, texCoord);
        }
    }

    return finalData;
}

float4 PS(VS_OUTPUT input) : SV_Target
{
    float4 finalData = bgData.Sample(samLinear, float2(input.vPosition.x / 1920., input.vPosition.y / 1080.));

    for (int i = 0; i < 8; ++i)
    {
        if (effects[i].type != 0)
        {
            finalData = GetEffectData(input.vPosition.xy, finalData, effects[i]);
        }
    }

    return finalData;
}

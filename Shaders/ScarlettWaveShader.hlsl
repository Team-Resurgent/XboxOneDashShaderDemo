cbuffer constValues : register(b0)
{
    float time;
    float unused1;
    float unused2;
    float unused3;
    float4 defaultColor;
    float4 bandColors[5];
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

float4 GetColorForBand(uint band)
{
    switch (band % 5)
    {
    case 0:
        return bandColors[0];
        break;
    case 1:
        return bandColors[1];
        break;
    case 2:
        return bandColors[2];
        break;
    case 3:
        return bandColors[3];
        break;
    case 4:
        return bandColors[4];
        break;
    }

    return float4(0, 0, 0, 0);
}

#define BandSize 100.0

float4 GetBandData(float xPos)
{
    xPos += 400;

    uint bandNumber = (uint)(xPos / BandSize);
    float bandStart = bandNumber * BandSize;
    float bandEnd = bandStart + BandSize;
    float lowerEdgeDist = xPos - bandStart;
    float higherEdgeDist = bandEnd - xPos;

    if (lowerEdgeDist < higherEdgeDist)
    {
        return float4(bandNumber, bandNumber, lowerEdgeDist, lowerEdgeDist / BandSize);
    }

    return float4(bandNumber, bandNumber + 1, higherEdgeDist, lowerEdgeDist / BandSize);
}

float4 GetBandColor(float adjustedTime, float yPix, float gradientMultiplier, uint bandNumber)
{
    // Look up the band color from the index
    float4 bandColor = GetColorForBand(bandNumber);
    bandColor *= gradientMultiplier;

    float bandTime = adjustedTime - (bandNumber * 2) + 6;

    // Now get the target where the band color starts adjusted by time
    // This also staggers the aniamtion by incorporating the band index
    float yTargetColor = 2400 - ((bandTime % 24.0) / 24.0 * 3880);

    // adjust by band
    float4 bandFill;
    float4 bandDefault = defaultColor;

    // get the next band color to interpolate
    if (yPix < yTargetColor)
    {
        if (bandTime < 24.0)
        {
            bandDefault = float4(0, 0, 0, 0);
        }

        float yFalloff = max((300.0 - (yTargetColor - yPix)) / 300.0, 0);
        if (yFalloff > 0)
        {
            yFalloff = (sin(PI * yFalloff - HALF_PI) + 1) / 2.0;
        }

        bandFill = lerp(bandDefault, bandColor, max(yFalloff, 0));
    }
    else
    {
        float distancePastY = yPix - yTargetColor;
        if (distancePastY < 1200.0)
        {
            float yFalloff = (1200 - distancePastY) / 1200.0;
            bandFill = lerp(bandDefault, bandColor, max(yFalloff, 0));
        }
        else
        {
            bandFill = bandDefault;
        }
    }

    return bandFill;
}

// This function generate the given pixel from a combination of coordinates and time
// The visualization is a set of vertical colored bands separated by lines at the seams
// The lines and coordinates are offset by time and shifted/modified by a sin wave to give it unique shape
float4 GetPixel(float xPix, float yPix)
{
    yPix -= 300;
    xPix += 0;

    // Rotate 45 degrees
    float2 pos_rotate = float2(xPix, yPix);
    float rads = radians(-45);
    float cFlare = cos(rads);
    float sFlare = sin(rads);
    float2 pos_rotated = mul(pos_rotate, float2x2(cFlare, -sFlare, sFlare, cFlare));
    xPix = pos_rotated[0];
    yPix = pos_rotated[1];

    float adjustedTime = time;

    // Calculate our modified X position value. This caclulation adds in a few components
    // The sinTilt values accounts for horizontally skewing the sin wave as a function of the y position
    // It also incorporates time to cause  slow sway of the entire animation left and right
    float sinTilt = (sin(adjustedTime / 4.0) * 20);
    float modifiedX = xPix + sinTilt + (sin(yPix / 260.0) * 240);

    // Call to get the band information of this x postion
    // This returns to us a group of data that includes what band the pixel is in,
    // what the closest edge and distance to it is, and how far into the band we are 
    // so we can later apply gradients to it
    float4 bandData = GetBandData(modifiedX);
    float bandNumber = bandData[0];
    float closestEdge = bandData[1];
    float distanceToEdge = bandData[2];
    float percentIntoBand = bandData[3];

    // In order to get our final value, we need to combine two pieces of information:
    //  1 - The color value we need if this pixel is in or within the glow of the border lines
    //  2 - The color values of the band at this location at time

    // Part 1 - Getting the line information
    // First get the value the border line contributes to the pixel. 
    // Don't bother doing anything if it's not withing range of a border or it's glow
    float lineValue = 0;
    float lineTime = adjustedTime - (closestEdge * 2) + 9;
    float glowWidth = bandNumber < closestEdge ? 50 : 30;

    // white lines are only shown every 3rd iteration
    if (distanceToEdge <= glowWidth &&
        (lineTime / 24.0) % 3 < 1.0)
    {
        float yTargetLine = 2500 - ((lineTime % 24.0) / 24.0 * 3680);

        // Get the initial percentage between the line and the edge of the potential glow
        // Then square it so that we have a nice n^2 falloff curve as opposed to just linear
        float glowValue = 1 - (distanceToEdge / glowWidth);
        glowValue *= glowValue;
        glowValue *= 0.6;

        // We have different logic we we are ahead or behind where the light point of the line is
        if (yPix < yTargetLine)
        {
            // If we're behind the point we have two things to deal with. Our final value is the sum of both:
            // 1 - the tail glow behind the point
            // 2 - the actual line itself
            float distPastY = yTargetLine - yPix;

            float leadingDistance = 200.0;
            float leadingFadeDistance = 500.0;

            // Now get the raw value of the line if our pixel is very close to it
            float targetLineWidth = (leadingDistance - distPastY) / leadingDistance + 1;
            targetLineWidth = max(targetLineWidth, 1.0);

            glowValue *= targetLineWidth - 1.0;

            float borderValue = 0;
            if (targetLineWidth > 0)
            {
                float borderDiff = 1.0 + targetLineWidth - distanceToEdge;
                if (borderDiff > 2.0)
                {
                    borderValue = 1.0;
                }
                else if (borderDiff > 0)
                {
                    borderValue = borderDiff / 2.0;
                }
            }

            // Finally, if the line is too far away, it too will fade out linearly
            if (distPastY > leadingDistance)
            {
                if (distPastY > leadingFadeDistance)
                {
                    borderValue = 0;
                }
                else
                {
                    borderValue *= ((leadingFadeDistance - distPastY) / (leadingFadeDistance - leadingDistance));
                }
            }

            // Our final value is the sum of the border line and the glow
            lineValue = min(glowValue + borderValue, 1.0);
        }
        else if (yPix > yTargetLine)
        {
            // If we're behind the point we have two things to deal with. Our final value is the sum of both:
            // 1 - the tail glow behind the point
            // 2 - the actual line itself
            float distPastY = yPix - yTargetLine;

            // Now get the raw value of the line if our pixel is very close to it
            float targetLineWidth = (200 - distPastY) / 200.0 + 1;
            targetLineWidth = max(targetLineWidth, 1.0);

            glowValue *= targetLineWidth - 1.0;

            float borderValue = 0;
            float borderDiff = 1.0 + targetLineWidth - distanceToEdge;
            if (borderDiff > 2.0)
            {
                borderValue = 1.0;
            }
            else if (borderDiff > 0)
            {
                borderValue = borderDiff / 2.0;
            }

            // Finally, if the line is too far away, it too will fade out linearly
            if (distPastY > 200.0)
            {
                if (distPastY > 600.0)
                {
                    borderValue = 0;
                }
                else
                {
                    borderValue *= ((600.0 - distPastY) / 400.0);
                }
            }

            // Our final value is the sum of the border line and the glow
            lineValue = min(glowValue + borderValue, 1.0);
        }
    }

    float gradientPercent = (percentIntoBand / 4.0) + 0.55;
    float4 bandFill = GetBandColor(adjustedTime, yPix, gradientPercent, bandNumber);

    if (distanceToEdge < 1.0)
    {
        // The gradient application on the adjacent band is one of the two extremes based on if we're sampling the top or bottom neighbor
        float gradientPercent = percentIntoBand < 0.5 ? 0.80 : 0.55;
        uint nextbandNumber = percentIntoBand < 0.5 ? bandNumber - 1 : bandNumber + 1;

        float4 nextBandColor = GetBandColor(adjustedTime, yPix, gradientPercent, nextbandNumber);

        float distBlendPercentage = (distanceToEdge / 2.0) + 0.5;
        bandFill = lerp(nextBandColor, bandFill, distBlendPercentage);
    }

    // Our final pixel value is a interoplation between our final band color 
    // and the line color based on how strong the line is at this point
    return lerp(bandFill, float4(1, 1, 1, 1), lineValue);
}

float rand(float2 co) {
    return frac(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
}

float4 PS(VS_OUTPUT input) : SV_Target
{
    float4 pixelVal = GetPixel(input.vPosition.x + 0.5, input.vPosition.y + 0.5);
    float noise = (rand(input.vPosition.xy) / 25.0) + 0.98;
    return pixelVal * noise;
}

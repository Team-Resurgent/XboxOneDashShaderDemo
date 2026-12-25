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

float rand(float2 co) {
    return frac(sin(dot(co, float2(12.9898, 78.233))) * 43758.5453);
}

float2 GetSpread(float xPos)
{
    float ribbonMin = 0;
    float ribbonMax;
    float ribbonWidth;
    float index = 0;
    float reduction = 0;
    while (true)
    {
        // Determine the ribbon width as a factor of time and slowly reducing ribbon sizes
        ribbonWidth = (cos(time / 5. - (index / 1.5)) * 40) + 250 - reduction;
        reduction += 2.0;

        // Reduce the user colored ribbon
        if (index == 4.)
        {
            ribbonWidth *= 0.75;
        }
        
        ribbonMax += ribbonWidth;
        if (xPos < ribbonMax)
        {
            // Determine the pixels that need blending because they are very near a edge between ribbons
            // We return this as the subpixel distance to the line so the caller can interpolate colors
            // We also overload this value as negative to mean "blend with the previous ribbon"
            // or positive to mean "blend with the next ribbon"
            float subDist = 1.0;

            if (xPos - ribbonMin < 1.0)
            {
                subDist = (xPos - ribbonMin) / -1.0;
            }
            else if (ribbonMax - xPos < 1.0)
            {
                subDist = (ribbonMax - xPos) / 1.0;
            }

            return float2(index + ((xPos - ribbonMin) / ribbonWidth), subDist);
        }

        ribbonMin = ribbonMax;
        index += 1.0;
    }

    return float2(0, 0);
}

float4 PS(VS_OUTPUT input) : SV_Target
{
    // Skew the pixels as a factor of time
    float skewFactor = (sin(time / 10.) / 2.) + 1.7;

    // create a skewed x pixel to map to the vertical ribbons. This creates the bending effect
    float skew = input.vPosition.x + input.vPosition.y / skewFactor + (pow(input.vPosition.y, 2.0) / 3000.0);

    // Get our data about this pixel which tells us which ribbon it's in, how far into the ribbon it is,
    // and potentially any mixing we need to do to smooth edges
    float2 spread = GetSpread(skew);
    uint ribbon = floor(spread[0]);
    float percIntoRibbon = frac(spread[0]);

    // index 5 is the user color ribbon
    float4 col;
    if (ribbon == 4)
    {
        col = defaultColor * 0.8;
    }
    else
    {
        col = themeColor;
    }

    // Adjust the color based on a gradient to the ribbons have depth. The first half does not have a gradient
    float4 final;
    if (percIntoRibbon < 0.5)
    {
        final = col;
    }
    else
    {
        final = lerp(col, float4(0.06, 0.06, 0.06, 0), (percIntoRibbon - 0.5) * 2.);
    }

    // This is the code for pixels close to an edge so we can sample the next/previous ribbon and blend
    if (spread[1] != 1.0)
    {
        if (spread[1] < 0)
        {
            // subsample to the previous index
            final = lerp(float4(0.06, 0.06, 0.06, 0), final, 0.5 + (spread[1] * -0.5));
        }
        else
        {
            // subsample next index
            final = lerp((ribbon + 1) == 4 ? defaultColor * 0.8 : themeColor, final, 0.5 + (spread[1] * 0.5));
        }
    }
    
    
    float noise = (rand(input.vPosition.xy) / 25.0) + 0.98;
    return final * noise;
}

#pragma once

///////////////////////////////////////////////////
// POST PROCESSING: ADJUST DARK AND LIGHT LEVELS //
///////////////////////////////////////////////////
//
// These control the darkness, lightness, smoothness of dark transition, and smoothness of light trasition.
// Dark levels are smoothly raised, bright levels are smoothly reduced, and middle values remain the same.
// 
// If this ever needs adjusting, please note that due to the smoothness, actual min/max bounds may differ.
// It is easiest to play around with the equation through a graphing program, and visually see what the tweaks do.
//
// While the equations below don't show everything AdjustDarkLightLevels does, they show the base independent channel curve.
// Given input channel color x with output channel color y, it produces an s-shaped curve.
// Compare the s-shaped surve to the identity equation y=x to compare how it alters the colors
//
// ====Equations to graph (then play with sliders for s1, s2, k1, k2)=====
// [Equation]                               [Representation in Code]
// s1 = -0.01145f                           _LEVELS_LOWER_MIN_BOUND
// s2 = (1.0f - (-0.01145f))                _LEVELS_UPPER_MAX_BOUND
// k1 = -0.2                                _LEVELS_LOWER_SMOOTHNESS_FACTOR
// k2 = 0.2                                 _LEVELS_UPPER_SMOOTHNESS_FACTOR
//  a = x                                   eq2
//  b = s1                                  eq1
//  c = s2                                  eq3
// h1 = max(0, min (1, (b-a)/k1 + 0.5))     _AdjustLevelsFn
// h2 = max(0, min(1, (a-c)/k2 + 0.5))      _AdjustLevelsFn
// m1 = h1 * (1-h1) * k1                    _AdjustLevelsFn
// m2 = h2 * (1-h2) * k2                    _AdjustLevelsFn
//  f = h1*a + (1-h1) * b - m1 * 0.5        AdjustDarkLightLevels
//  g = h2 * c + (1-h2) * a - m2 * 0.5      AdjustDarkLightLevels
//  F = max(min(f, 0.5), g))                AdjustDarkLightLevels
//
// =====What F(x) looks roughly like (in monospace ASCII art)=====
// ** Not to scale **
//  1 |                                          
//    |                            _____  250/255
//    |                   ____—————              
//    |                  /                       
//    |                 /                        
//    |                /                         
//    |               /                          
//    |          ____/                           
//    |_____—————                         5/255  
//    |                                          
//    +________________________________          
//   0                                1          
//

// Determine a default, in case hlsl including this did not specify one
#ifndef ADJUST_DARKLIGHT_LEVELS_STRENGTH
    #define ADJUST_DARKLIGHT_LEVELS_STRENGTH 1
#endif

// Level adjustments and min/max bound //
// Most uses will be strength 1 to 3
// Constants that allow a specific min/max dark/light color channel to be achieved
// TIP: For comparison of levels, set time equal to some constant value so shader is always the same still image
//      Then, make adjustment, take screenshot, and then compare screenshots to before and after
//      The constant min bound value is about equal to the X/255 value once you hit strength 5, but before that it can be quite different
#if ADJUST_DARKLIGHT_LEVELS_STRENGTH == 1
    // Assuming smoothness factors of -0.2f and 0.2f, targets min color 5/255 == 0.0196078431 and max 250/255 == 0.980392157
    #define _LEVELS_LOWER_MIN_BOUND  -0.01145f
    #define _LEVELS_UPPER_MAX_BOUND  (1.0f - (-0.01145f))
#elif ADJUST_DARKLIGHT_LEVELS_STRENGTH == 2
    // Assuming smoothness factors of -0.2f and 0.2f, targets min color 10/255 == 0.0392156863 and max 245/255 == 0.960784314
    #define _LEVELS_LOWER_MIN_BOUND  0.025236f
    #define _LEVELS_UPPER_MAX_BOUND  (1.0f - (0.025236f))
#elif ADJUST_DARKLIGHT_LEVELS_STRENGTH == 3
    // Assuming smoothness factors of -0.2f and 0.2f, targets min color 15/255 == 0.0588235294 and max 240/255 == 0.941176471
    #define _LEVELS_LOWER_MIN_BOUND  0.053392f
    #define _LEVELS_UPPER_MAX_BOUND  (1.0f - (0.053392f))
#elif ADJUST_DARKLIGHT_LEVELS_STRENGTH == 4
    // Assuming smoothness factors of -0.2f and 0.2f, targets min color 20/255 == 0.0784313725 and max 235/255 == 0.921568627
    #define _LEVELS_LOWER_MIN_BOUND  0.077122f
    #define _LEVELS_UPPER_MAX_BOUND  (1.0f - (0.077122f))
#elif ADJUST_DARKLIGHT_LEVELS_STRENGTH == 5
    // Assuming smoothness factors of -0.2f and 0.2f, targets min color 25/255 == 0.0980392157 and max 230/255 == 0.901960784
    #define _LEVELS_LOWER_MIN_BOUND  0.098029f
    #define _LEVELS_UPPER_MAX_BOUND  (1.0f - (0.098029f))
#elif ADJUST_DARKLIGHT_LEVELS_STRENGTH == 6
    // Assuming smoothness factors of -0.2f and 0.2f, targets min color 30/255 == 0.1176470588 and max 225/255 == 0.882352941
    #define _LEVELS_LOWER_MIN_BOUND  0.117640f
    #define _LEVELS_UPPER_MAX_BOUND  (1.0f - (0.117640f))
#elif ADJUST_DARKLIGHT_LEVELS_STRENGTH == 7
    // Assuming smoothness factors of -0.2f and 0.2f, targets min color 35/255 == 0.1372549020 and max 220/255 == 0.862745098
    #define _LEVELS_LOWER_MIN_BOUND  0.137254f
    #define _LEVELS_UPPER_MAX_BOUND  (1.0f - (0.137254f))
#elif ADJUST_DARKLIGHT_LEVELS_STRENGTH == 8
    // Assuming smoothness factors of -0.2f and 0.2f, targets min color 40/255 == 0.1568627451 and max 215/255 == 0.843137255
    #define _LEVELS_LOWER_MIN_BOUND  0.156869f
    #define _LEVELS_UPPER_MAX_BOUND  (1.0f - (0.156869f))
#elif ADJUST_DARKLIGHT_LEVELS_STRENGTH == 9
    // Assuming smoothness factors of -0.2f and 0.2f, targets min color 45/255 == 0.1764705882 and max 210/255 == 0.823529412
    #define _LEVELS_LOWER_MIN_BOUND  0.176470f
    #define _LEVELS_UPPER_MAX_BOUND  (1.0f - (0.176470f))
#elif ADJUST_DARKLIGHT_LEVELS_STRENGTH == 10
    // Assuming smoothness factors of -0.2f and 0.2f, targets min color 50/255 == 0.1960784314 and max 205/255 == 0.803921569
    #define _LEVELS_LOWER_MIN_BOUND  0.1960784f
    #define _LEVELS_UPPER_MAX_BOUND  (1.0f - (0.1960784f))
#else
    // Shader specified something invalid, so try to run something invalid that will fail fast
    FAIL_FAST_CRASH
#endif

// Smoothness factor //
// When dark or light extreme colors are adjusted, specifies how smooth the transition is
// IMPORTANT: Modifying these unfortuantely will involve having to modify the strength variables above to get the same min/max color
#define _LEVELS_LOWER_SMOOTHNESS_FACTOR -0.2f
#define _LEVELS_UPPER_SMOOTHNESS_FACTOR  0.2f

// Given an evaluated equation a, evaluated equation b, and smootheness factor s, calculate a smoothness level fn for AdjustLevels
float _AdjustLevelsFn(float a, float b, float s)
{
    float h = saturate(mad(b - a, rcp(s), 0.5f)); // Optimized form of: max(0.0f, min(1.0f, (b - a) * rcp(s) + 0.5f));
    float hInv = (1.0f - h);
    float m = h * hInv * s;
    return mad(m, -0.5f, mad(h, a, hInv * b));    // Optimized form of: (h * a + hInv * b - m * 0.5f)
}

// Given RGB pixel color, adjusts the darkness and brightness levels in a smooth manner while preserving contrast where possible.
// This method will make sure that at least one RGB channel is moved sufficiently close to the min/max allowed.
// Specifying [1,1,1] tint will raise the dark or lower the light levels equally across the RGB channels.
// Specifying another tint will selectively cause the stronger tint channels to take on more of the burden of level adjustment.
//      darkTint:  Non-zero color to tint the dark gain
//      lightTint: Non-zero color to tint the light reduction
float3 AdjustDarkLightLevels(float3 rgb, float3 darkTint = float3(1.0f, 1.0f, 1.0f), float3 lightTint = float3(1.0f, 1.0f, 1.0f))
{
    // Ensure proper [0-1] bounds for rgb
    rgb = saturate(rgb);

    // Define and evaluate three equations that we want to smoothly transtion from/to
    //  Eq1: A horizontal line of height _LEVELS_LOWER_MIN_BOUND
    //  Eq2: An x=y line to not impact colors in the middle of dark/light, max/min to select only a single channel
    //  Eq3: A horizontal line of height _LEVELS_UPPER_MAX_BOUND
    const float eq1 = _LEVELS_LOWER_MIN_BOUND;
    const float eq2_max = max(rgb.r, max(rgb.g, rgb.b));
    const float eq2_min = min(rgb.r, min(rgb.g, rgb.b));
    const float eq3 = _LEVELS_UPPER_MAX_BOUND;

    // Normalize the tint colors, dark to add, and light being inverse normal to remove
    const float3 darkNormal = normalize(darkTint);
    const float3 lightInvNormal = normalize(rcp(lightTint));

    // Raise dark levels such that each tint channel picks up some slack for increasing, with the strongest tint channel/s raising it the most
    const float darkAdjusted = _AdjustLevelsFn(eq2_max, eq1, _LEVELS_LOWER_SMOOTHNESS_FACTOR);
    const float3 darkLevels = mad(darkNormal, abs(darkAdjusted - eq2_max), rgb);

    // Lower light levels such that each tint channel picks up some slack for decrease, with the weakest tint channel/s reducing it the most
    const float lightAdjusted = _AdjustLevelsFn(eq2_min, eq3, _LEVELS_UPPER_SMOOTHNESS_FACTOR);
    const float3 lightLevels = mad(-lightInvNormal, abs(lightAdjusted - eq2_min), rgb);

    // Use the dark levels for less than halfway through 0 to 1, otherwise light levels
    // For extreme end levels where it matters, the correct light or dark result value will be picked
    // When the rgb is towards middle values (say 0.2 to 0.8), darkLevelsIncreased ~= lightLevelsDecreased, and either is fine to pick
    return max(min(darkLevels, 0.5f), lightLevels);
}

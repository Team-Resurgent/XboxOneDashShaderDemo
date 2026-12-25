

cbuffer constValues : register(b0)
{
    float time;
    float resolutionX;
    float resolutionY;
    float isIdleFloat;
    float4 defaultColor;
};

////////////
// COMMON //
////////////

// Define a strength for AdjustDarkLightLevels before including PostProcess
#define ADJUST_DARKLIGHT_LEVELS_STRENGTH 1
#include "PostProcess.hlsli"

///////////////
// CONSTANTS //
///////////////

// Math Constants
#define QUARTER_PI  0.7853981f
#define HALF_PI     1.5707963f
#define PI          3.1415926f
#define TWO_PI      6.2831853f

// Scene Constants
#define SCENE_SPEED_FAST 0.0125f
#define SCENE_SPEED_NORMAL 0.0100f
#define SCENE_SPEED_SLOW 0.0075f
#define SCENE_SPEED SCENE_SPEED_NORMAL

// Parallax tunnel constants
// The longer the tunnel, the faster it will be to travel the same distance, and further apart the elements
// The shorter the tunnel, the more squished and slow things get
#define TUNNEL_PLANE_COUNT  6.0f
#define TUNNEL_FRONT 2.0f
#define TUNNEL_BACK 5.0f

// Light mote constants
#define LIGHTMOTE_GLOBAL_SCALE 5.0f
#define LIGHT_UNDERSHINE 0.0f
#define LIGHT_OVERSHINE 24.0f
#define LIGHT_AMBIENT_ADD 4.0f
#define LIGHTMOTE_TRANSPARENCY_SPARSITY 0.5f

// Plane
#define PLANE_ROTATE_SPEED_MULTIPLIER 0.00125f

// Smoke
#define SMOKE_DIM_MULTIPLIER  1.0f
#define OVERALL_SMOKE_DIM_MULTIPLIER 0.8f
#define PARTICLE_VIBRATE_SPEED_MULTIPLIER   0.75f

// Wind
// Having some wind will offset by 64.0f to avoid (0,0) being in the center of the screen, which can have a bit of lack of motes
// But don't offset by too much, or the "wind" will be too strong
#define WIND_SCROLL_POWER_GALE  10000.0f
#define WIND_SCROLL_POWER_FAST   1000.0f
#define WIND_SCROLL_POWER_GENTLE 164.0f
#define WIND_SCROLL_POWER WIND_SCROLL_POWER_GENTLE

///////////////////////////
// COMMON MATH FUNCTIONS //
///////////////////////////
float2 Rotate2D(float rads, float2 v)
{
    float s, c;
    sincos(rads, s, c);
    return float2(mad(v.x, c, -v.y * s), mad(v.x, s, v.y * c));
}

////////////
// HASHES //
////////////
float QuickHash1(float x)
{
    return frac(x * 4131.5453f);
}

float QuickHash2(float x)
{
    return frac(x * 6917.12727f);
}

float QuickHash3(float x)
{
    return frac(x * 4888.93027f);
}

float QuickHash4(float x)
{
    return frac(x * 2171.5453f);
}

float QuickHash5(float x)
{
    return frac(x * 5917.12727f);
}

float QuickHash6(float x)
{
    return frac(x * 1848.23027f);
}

//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////
// NOISE                                                                                                                                            //
// Inspiration for base Noise performance and references to noise functions from:                                                                   //
//      Mark Jarzynski and Marc Olano, Hash Functions for GPU Rendering, Journal of Computer Graphics Techniques (JCGT), vol. 9, no. 3, 21-38, 2020 //
//      http://www.jcgt.org/published/0009/03/02/                                                                                                   //
//                                                                                                                                                  //
// Modifications done where relevant                                                                                                                //
//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////

// Very fast noise, typically used for gradient banding reduction, but seems to work well for us here
//
// Interleaved Gradient Noise
//  - Jimenez, Next Generation Post Processing in Call of Duty: Advanced Warfare
//    Advances in Real-time Rendering, SIGGRAPH 2014
float InterleavedGradientNoise(float2 uv)
{
    const float3 magic = float3(0.06711056f, 0.00583715f, 52.9829189f);
    return frac(magic.z * frac(dot(uv, magic.xy)));
}

// Second fastest noise--works on Xbox but has artifacts on some PC's
// For some PC testing, try return frac(sin(dot(sin(uv), float2(12.9898, 78.233))) * 4131.5453);
//
// UE4 RandFast function
float UE4RandFast(float2 uv)
{
    uv = mad((0.00023148148f), uv, float2(0.25f, 0.0f));
    float state = frac(dot(uv * uv, float2(3571.0f, 3571.0f)));
    return frac(state * state * 7142.0f);
}

// Based on UE4RandFast
// Helper function for fast value noise
float FastValueNoise2DHelper(float2 uv)
{
    return frac(dot(uv, float2(3571.0f, 3571.0f)));
}

///////////
// SMOKE //
///////////

// Calculates ValueNoise very efficiently
// Renders fine on Xbox, but less so on PC
// For some PCs, try return frac(sin(dot(sin(uv), float2(12.9898, 78.233))) * 4131.5453);
float FastValueNoise2D(float2 uv)
{
    // Great a typical tiled grid, and warp the gridUV by a function
    float2 gridId = floor(uv);
    float2 gridUV = frac(uv);

    // Here are three options we can use for Grid warping for the noise:
    //      1) Do not warp the gridUV, which is cheapest, but least smooth
    //      2) Warp by Perlin original method y = x^2 * (3 - 2x)
    //      3) Warp by Perlin improved method y = x^3 * (x * (6x - 15) + 10)
    // For now, use option 3 for smoothest
    gridUV = pow(gridUV, 3.0f) * mad(gridUV, mad(gridUV, 6.0f, -15.0f), 10.0f);

    // Set up the four possible values of x and y of the grid square (x, y, x+1, y+1)
    float4 coords = float4(gridId, gridId) + float4(0.0f, 0.0f, 1.0f, 1.0f);

    // Now do an optimized form of UE4RandFast below, mixed with 2D value noise
    // Doing it this way is more performant than calling UE4RandFast for each point

    // Do some randomizing of the coordinates
    float4 morphedCoords = mad((0.00023148148f), coords, float4(0.25f, 0.0f, 0.25f, 0.0f));

    // Square the four corners of the grid, and throw them into the value noise helper
    float4 gridCornerNoise = float4(
        FastValueNoise2DHelper(morphedCoords.xy * morphedCoords.xy),
        FastValueNoise2DHelper(morphedCoords.zy * morphedCoords.zy),
        FastValueNoise2DHelper(morphedCoords.xw * morphedCoords.xw),
        FastValueNoise2DHelper(morphedCoords.zw * morphedCoords.zw));

    // Finish by randomizing some more, and getting the corners into the range 0.0f to 1.0f
    // Mapping:
    //      gridCornerNoise.x == x0y0
    //      gridCornerNoise.y == x1y0
    //      gridCornerNoise.z == x0y1
    //      gridCornerNoise.w == x1y1
    gridCornerNoise = frac(gridCornerNoise * gridCornerNoise * 7142.0f);

    // Interpolate across the bottom left and bottom right of the tile
    float y0Line = lerp(gridCornerNoise.x, gridCornerNoise.y, gridUV.x);

    // Iterpolate across the top left and top right of the grid tile
    float y1Line = lerp(gridCornerNoise.z, gridCornerNoise.w, gridUV.x);

    // Now that we've done x, interpolate the bottom line with the top line
    return lerp(y0Line, y1Line, gridUV.y);
}

struct FBMValueNoiseValue
{
    float Displacement;
    float Amplitude;
    float OperationAddOrSubtract;
};

// Define FBM value noise octave table
// Offset the displacement by a bit to look better
#define FBM_DISPLACEMENT_BASE 4.0f
#define SMOKE_OCTAVE_COUNT 5
static struct FBMValueNoiseValue FBMValueNoiseOctaveData[] =
{
    { FBM_DISPLACEMENT_BASE * 1.0f + 0.0f,    1.0f,  1.0f }, // Octave0
    { FBM_DISPLACEMENT_BASE * 2.0f + 0.3f,    0.5f,  1.0f }, // Octave1
    { FBM_DISPLACEMENT_BASE * 4.0f + 0.7f,   0.25f, -1.0f }, // Octave2
    { FBM_DISPLACEMENT_BASE * 8.0f + 0.5f,  0.125f,  1.0f }, // Octave3
    { FBM_DISPLACEMENT_BASE * 16.0f + 0.6f, 0.0625f, -1.0f }  // Octave4
};

float FBMValueNoise(float2 uv)
{
    float outRGB = 0;

    // Create FBM octaves of the value noise
    [unroll]
    for (int octaveIndex = 0; octaveIndex < SMOKE_OCTAVE_COUNT; octaveIndex++)
    {
        FBMValueNoiseValue octaveData = FBMValueNoiseOctaveData[octaveIndex];

        if (octaveData.OperationAddOrSubtract == -1.0f && outRGB <= 0.0f)
        {
            continue;
        }

        // Add in the noise
        outRGB += (FastValueNoise2D(uv * octaveData.Displacement) * octaveData.Amplitude) * octaveData.OperationAddOrSubtract;;
    }

    // Decrease brightness, and ensure reasonable bounds
    // We should consider multiplying by a different number
    return saturate(outRGB * 0.5f);
}

///////////
// COLOR //
///////////
float3 GetUserColor()
{
    // Colors are a bit weak based on how we are blending, so increase a bit
    return defaultColor.rgb * 4.0f;
}

///////////
// SCENE //
///////////
// Returns a mask for a light mote
float GetLightMask(float2 uv, float intensity, float lightSize)
{
    // Regular light physics is 1 / distance^2, but provide intensity to simulate more/less intense
    // Also add in ambient shine
    float lightFalloff = rcp(pow(length(uv), intensity)) + LIGHT_AMBIENT_ADD;

    // Scale the light by the size
    float light = lightFalloff * lightSize;

    // Limit how far light can shine, so it doesn't bleed into other grid ceels when in a Grid
    return light * smoothstep(LIGHT_UNDERSHINE, LIGHT_OVERSHINE, light);
}

// Gets the color contribution of a grid cell in the tilemap
// Offset from the grid space we are working on, (0,0) is self, and anything else is a neighbor
float3 GetLightMote(float2 gridTileUV, float2 gridTileLocation, float planeIndex, float3 lightColor, float timestep)
{
    // Offset the seed by an arbitrary amount based on the planeIndex (z)
    // This will help prevent grid cells of different layers from getting the same seed, so that x, y, and z are taken into account
    float2 seedInput = mad(float2(planeIndex, planeIndex) + 1.0f, 24.1897f, gridTileLocation);

    // Calculate a random seed for the given light mote tile (x, y, z)
    float seed = InterleavedGradientNoise(seedInput);

    // Generate random hashes based off this seed
    float rand1Main         = QuickHash1(seed);
    float rand2Main         = QuickHash2(seed);
    float rand3Size         = QuickHash3(seed);
    float rand4VibratePhase = QuickHash4(seed);
    float rand5Vibrate      = QuickHash5(seed);
    float rand6VibrateSpeed = QuickHash6(seed);

    // Shift the light within the grid tile by a random amount
    // We'll want the motes to stay within their cells, and we want them to move, so we want them to be in some nonzero range to likely no more than 0.3
    // This PosShift can also go negative below
    float2 lightPosShift = mad(0.2f, -float2(rand1Main, rand2Main), float2(0.3f, 0.3f)); // 0.1 to 0.3

    // Determine the internal movement phase and speed of this light mote
    float vibrateSpeed = lerp(15.0f, 40.0f, rand6VibrateSpeed) * PARTICLE_VIBRATE_SPEED_MULTIPLIER;
    float vibratePhase = lerp(10.0f, 1000.0f, rand4VibratePhase);
    float rotationPositionRadians = mad(timestep, vibrateSpeed, vibratePhase);

    // Add to the shift the light mote by this internal amount, and make them vibrate in some circular pattern
    // Make sure that the overall shift in x or y doesn't exceed the maximum bounds stated above
    float s, c;
    sincos(rotationPositionRadians, s, c);
    if (rand5Vibrate >= 0.0f && rand5Vibrate < 0.20f)
    {
        lightPosShift.x *= mad(s, 1.0f, 0.0f);
        lightPosShift.y *= mad(c, 1.0f, 0.0f);
    }
    else if (rand5Vibrate >= 0.20f && rand5Vibrate < 0.4f)
    {
        lightPosShift.x *= mad(c, 1.0f, 0.5f);
        lightPosShift.y *= mad(s, 1.0f, 0.5f);
    }
    else if (rand5Vibrate >= 0.4f && rand5Vibrate < 0.6f)
    {
        lightPosShift.x *= mad(s, 0.5f, 0.0f);
        lightPosShift.y *= mad(c, 1.0f, 0.0f);
    }
    else if (rand5Vibrate >= 0.6f && rand5Vibrate < 0.8f)
    {
        lightPosShift.x *= mad(c, 0.5f, 0.0f);
        lightPosShift.y *= mad(s, 1.0f, 0.0f);
    }
    else
    {
        lightPosShift.x *= mad(s, 0.75f, 0.0f);
        lightPosShift.y *= mad(c, 0.5f, 0.0f);
    }

    // Shift the light mote
    float2 lightUV = gridTileUV - lightPosShift;

    // Create a random size scale, that is consistent for this grid tile location
    float lightSizeScale = lerp(0.8f, 1.0f, rand3Size);

    // Randomize the light intensity and size
    float lightIntensity = lerp(1.0f, 1.2f, rand1Main);
    float lightSize = lerp(0.08f, 0.1f, rand1Main);

    // Skew the lights, very slightly, so they aren't perfect circles
    float skewTime = sin(mad(timestep, 2.0f, rand2Main * TWO_PI));
    lightUV.x += lightUV.y * skewTime * 0.1f;

    // Create the mask that will be used for the light
    float lightMask = GetLightMask(lightUV, lightIntensity, lightSize);

    // Make some of the light motes transparent
    if (rand2Main > LIGHTMOTE_TRANSPARENCY_SPARSITY)
    {
        float smoothTime = ((skewTime + 1.0f) * 0.5f);
        float max = lerp(0.5f, 5.0f, smoothTime);
        lightMask = smoothstep(0.0f, max, lightMask);
    }

    // Return the light, colored and scaled
    return lightMask * lightColor * lightSizeScale * LIGHTMOTE_GLOBAL_SCALE;
}

// Returns a plane of light motes
float3 LightMotePlane(float2 uv, float planeIndex, float3 lightColor, float timestep)
{
    // Get a light mote, for this given grid cell
    return GetLightMote(frac(uv) - 0.5f, floor(uv), planeIndex, lightColor, timestep);
}

// Creates a parallax tunnel
float3 LightMoteSmokeScene(float2 uv, float timestep, float3 sceneColor)
{
    float3 outRgb = float3(0.0f, 0.0f, 0.0f);

    // Determine idle
    bool isIdle = any(isIdleFloat);

    // Compute direction and how much the scene pans
    // Changing the scenePanAmount will also change how fast the parallax effect is
    float sceneDirection = sin(timestep * 0.00008f);
    float scenePanAmount = mad(sceneDirection, 200.0f, (824.0f * sceneDirection));

    // Create an additive layer that the smoke will blend with
    float3 smokeSingleLayer = float3(0.5f, 0.5f, 0.5f) * sceneColor * SMOKE_DIM_MULTIPLIER;

    // Calculate outside the loop for plane rotate amount and speed
    // Range of 0.0f to TWO_PI for PI, but 0.0f to PI for HALF_PI
    // TODO: For some reason Rotating by more than HALF_PI phase above gives a stutter on rotate, for now, fix by just using HALF_PI
    float planeRotateSpeed = (sin(timestep) + 1.0f) * HALF_PI * PLANE_ROTATE_SPEED_MULTIPLIER;

    // Create the tunnel planes
    float planeId = 0.0f;
    [unroll]
    for (int planeIndex = 0; planeIndex < TUNNEL_PLANE_COUNT; planeIndex++)
    {
        planeId += rcp(TUNNEL_PLANE_COUNT);

        // Determine the depth/order of this plane in Z, frac of the time + id allows the planes to keep cycling
        float planeZ = frac(timestep + planeId);

        // ScaleZ helps determine the depth of the tunnel, field of view, and travel distance via lerp
        // At time 0, the first plane is the backmost, and the last plane is the frontmost
        float scaleZ = lerp(TUNNEL_BACK, TUNNEL_FRONT, planeZ);

        // Pan the plane, to randomize the position of the plane (to avoid repeat effect if desired)
        // By panning each layer a different amount, you get some advanced looking parallax (elements travel across the screen in a more interesting manner)
        // Apply any wind also
        float2 planePan = float2(planeId, planeId) * scenePanAmount + WIND_SCROLL_POWER;

        // Move the plane in Z
        // Adjust uv adjusted by depth traveled in z, pan
        float2 planeUV = mad(uv, scaleZ, planePan);

        // Get a random amount that this plane is already rotated by
        float randPlaneRotationPhase = UE4RandFast(float2(planeId, planeId)) * TWO_PI;

        // Rotate each individual plane by time, to create a parallax effect
        // The planeUV being multiplied by this allows for a different travel direction for each plane
        // The reason for this is simple--we rotate at the origin, and points further from origin in a rotating circle go faster
        planeUV = Rotate2D(randPlaneRotationPhase + planeRotateSpeed, planeUV);

        // Add Light Motes
        float3 plane = LightMotePlane(planeUV, asfloat(planeIndex), sceneColor, timestep);

        // SmoothTransition will let let the plane fade in towards the end of the tunnel, instead of popping in suddenly
        plane *= smoothstep(1.0f, 0.9f, planeZ) * planeZ;

        // Clamp the lights to something reasonable, so that the smoke can effect them somewhat, but not dim the brightest lights completely
        plane = clamp(0.0f, 1.5f, plane);

        // Only do smoke if we are not idle, and we are a certain index
        // This should be kept to 2 to 3 planes of smoke
        if (!isIdle && (planeIndex == 2 || planeIndex == 4))
        {
            // Add in the base layer that the smoke will blend off of
            plane += smokeSingleLayer;

            // Get the smoke plane UV--uses the scene UV, not the planeUV--and then rotate it
            float2 smokePlaneUV = mad(uv, TUNNEL_FRONT, planePan);
            smokePlaneUV = Rotate2D(planeRotateSpeed + randPlaneRotationPhase, smokePlaneUV);

            // Depending on the plane, pick a different direction and speed of the smoke
            float2 smokeSpeed = float2(0.42f, 2.02f);
            if (planeIndex == 2)
            {
                smokeSpeed = float2(-0.42f, 2.02f);
            }
            else if (planeIndex = 4)
            {
                smokeSpeed = float2(-0.42f, -2.02f);
            }

            // Factor in the UV, speed, and time
            float2 fbmUV = mad(timestep, smokeSpeed, smokePlaneUV);
            
            // Generate the smoke mask
            float smokeMask = saturate(FBMValueNoise(fbmUV));

            // Multiply the place by the smoke mask, and some global multipler that will brighten or darken
            plane *= float3(smokeMask, smokeMask, smokeMask) * OVERALL_SMOKE_DIM_MULTIPLIER;
        }

        // Add this plane to the output
        outRgb += plane;
    }

    return outRgb;
}

////////////////
// PS/VS Main //
////////////////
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

float4 PS(VS_OUTPUT input) : SV_Target
{
    // Get the normalized coordinate for the input pixel coordinate, call it UV
    float2 Resolution = float2(resolutionX, resolutionY);
    float2 uv = mad(Resolution.xy, -0.5f, input.vPosition) * rcp(Resolution.y);

    // Fetch user color
    float3 userColor = GetUserColor();

    // Output the effect at a certain speed
    float3 scene = LightMoteSmokeScene(uv, time * SCENE_SPEED, userColor);

    // Post process the scene's dark/light levels
    float3 scenePostProcessed = AdjustDarkLightLevels(scene);

    // Output the color
    return float4(scenePostProcessed, 1.0f);
}

// Xbox One Dashboard Shader Demo
//
// Loads the HLSL background shaders recovered from the Xbox One dashboard/
// settings UWP app packages (Xbox.Dashboard / Microsoft.Xbox.Settings) and
// runs each one as a full-screen effect in a plain Win32 + Direct3D 11 app,
// so you can see what each background actually looks like animated.
//
// Controls:
//   Left / Right arrow   - previous / next shader
//   1-8                  - jump directly to a shader
//   Up / Down arrow       - previous / next color theme (accent color)
//   Escape                - quit
//
// Pass --demo on the command line to instead record a showcase video: it
// cycles through every shader (and, for the shaders with an accent color,
// every color theme), pipes the rendered frames into ffmpeg (must be on
// PATH), and writes demo.mp4 next to the exe.
//
// The shaders are compiled from source at startup with D3DCompileFromFile,
// from the Shaders\ folder next to this project (see GetShadersDir()).
//
// Notes on ImageEffectsShader: in the real dashboard this is a compositor
// that blends a live background capture with up to 8 timed transition
// effects (image reveals, light flares, ripple distortions) sampled from
// nine extra textures. Here it is driven with all effects disabled (an
// all-zero constant buffer) and a procedurally generated placeholder
// background texture, so it renders correctly but shows a plain static
// background rather than a live dashboard capture - that's expected, the
// real input textures aren't something this demo has access to.

#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#include <windows.h>
#include <wrl/client.h>
#include <d3d11.h>
#include <d3dcompiler.h>
#include <dwmapi.h>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <chrono>
#include <string>
#include <vector>
#include <cmath>

#pragma comment(lib, "d3d11.lib")
#pragma comment(lib, "d3dcompiler.lib")
#pragma comment(lib, "dxgi.lib")
#pragma comment(lib, "user32.lib")
#pragma comment(lib, "gdi32.lib")
#pragma comment(lib, "dwmapi.lib")

#define IDI_ICON1 101

// These DWM attributes are Windows 11-era and may not be in older SDK headers.
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif
#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif
#ifndef DWMWCP_ROUND
#define DWMWCP_ROUND 2
#endif
#ifndef DWMWA_CAPTION_COLOR
#define DWMWA_CAPTION_COLOR 35
#endif
#ifndef DWMWA_TEXT_COLOR
#define DWMWA_TEXT_COLOR 36
#endif
#ifndef DWMWA_BORDER_COLOR
#define DWMWA_BORDER_COLOR 34
#endif

namespace
{
    // Applies a modern (Windows 11) dark title bar: rounded corners, a dark
    // immersive caption using the Xbox accent green, and white caption text.
    // Silently does nothing on older Windows where these attributes aren't
    // recognized (DwmSetWindowAttribute just returns an error, which is fine
    // to ignore here).
    void ApplyModernTitleBar(HWND hwnd)
    {
        BOOL dark = TRUE;
        DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, &dark, sizeof(dark));

        DWORD corner = DWMWCP_ROUND;
        DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner, sizeof(corner));

        COLORREF caption = RGB(16, 124, 16);   // Xbox accent green
        DwmSetWindowAttribute(hwnd, DWMWA_CAPTION_COLOR, &caption, sizeof(caption));

        COLORREF text = RGB(255, 255, 255);
        DwmSetWindowAttribute(hwnd, DWMWA_TEXT_COLOR, &text, sizeof(text));

        COLORREF border = RGB(16, 124, 16);
        DwmSetWindowAttribute(hwnd, DWMWA_BORDER_COLOR, &border, sizeof(border));
    }
}

using Microsoft::WRL::ComPtr;

namespace
{
    const UINT kWidth = 1920, kHeight = 1080;
    const size_t kMaxCBufferBytes = 784; // size of the largest shader's cbuffer (ImageEffectsShader)

    struct ShaderEntry
    {
        const wchar_t* file;
        const char* name;
        int cbufferKind; // selects which FillConstants case applies
        bool needsTextures;
    };

    // cbufferKind values, matching the layouts in Shaders\*.hlsl:
    //   0 Spotlight: time,pad,pad,pad, float4 colors[3]
    //   1 TwoColor:  time,pad,pad,pad, float4 defaultColor, float4 themeColor   (Ripple/Bar/Gooey)
    //   2 TimeOnly:  time,pad,pad,pad                                           (DashOG)
    //   3 LightMote: time, resX, resY, isIdle, float4 defaultColor
    //   4 Wave:      time,pad,pad,pad, float4 defaultColor, float4 bandColors[5]
    //   5 ImageFx:   all zero (effects disabled), see needsTextures
    const ShaderEntry kShaders[] = {
        { L"SpotlightShader.hlsl",      "Spotlight",       0, false },
        { L"ScarlettRippleShader.hlsl", "Scarlett Ripple", 1, false },
        { L"BarShader.hlsl",            "Bar",             1, false },
        { L"DashOGShader.hlsl",         "Dash OG",         2, false },
        { L"GooeyShader.hlsl",          "Gooey",           1, false },
        { L"LightMoteShader.hlsl",      "Light Mote",      3, false },
        { L"ScarlettWaveShader.hlsl",   "Scarlett Wave",   4, false },
        { L"ImageEffectsShader.hlsl",   "Image Effects (compositor, placeholder bg)", 5, true },
    };
    const int kShaderCount = (int)(sizeof(kShaders) / sizeof(kShaders[0]));

    // Accent color themes, matching the set of color options Xbox dynamic
    // backgrounds offer (the user-selectable "theme color" in Settings ->
    // Personalization). Only the accent/ribbon color changes between themes;
    // the dark background tones are shared.
    struct ColorTheme { const char* name; float r, g, b; };
    const ColorTheme kThemes[] = {
        { "Green",   16 / 255.f, 124 / 255.f,  16 / 255.f },
        { "Blue",    13 / 255.f, 105 / 255.f, 216 / 255.f },
        { "Purple", 110 / 255.f,  54 / 255.f, 229 / 255.f },
        { "Magenta",223 / 255.f,  42 / 255.f, 145 / 255.f },
        { "Pink",   232 / 255.f, 116 / 255.f, 165 / 255.f },
        { "Orange", 240 / 255.f, 105 / 255.f,  12 / 255.f },
        { "Yellow", 255 / 255.f, 185 / 255.f,   0 / 255.f },
        { "Red",    209 / 255.f,  34 / 255.f,  47 / 255.f },
        { "Teal",     0 / 255.f, 178 / 255.f, 169 / 255.f },
        { "Gray",   136 / 255.f, 136 / 255.f, 136 / 255.f },
    };
    const int kThemeCount = (int)(sizeof(kThemes) / sizeof(kThemes[0]));
    int g_currentTheme = 0;

    struct Vertex { float x, y, z, w; };

    HWND g_hwnd = nullptr;
    ComPtr<ID3D11Device> g_device;
    ComPtr<ID3D11DeviceContext> g_context;
    ComPtr<IDXGISwapChain> g_swapChain;
    ComPtr<ID3D11RenderTargetView> g_rtv;
    ComPtr<ID3D11VertexShader> g_vs;
    ComPtr<ID3D11InputLayout> g_inputLayout;
    ComPtr<ID3D11Buffer> g_vertexBuffer;
    ComPtr<ID3D11Buffer> g_constantBuffer;
    ComPtr<ID3D11RasterizerState> g_rasterState;
    ComPtr<ID3D11DepthStencilState> g_depthState;
    ComPtr<ID3D11SamplerState> g_sampler;
    ComPtr<ID3D11ShaderResourceView> g_placeholderBgSrv;
    ComPtr<ID3D11ShaderResourceView> g_blackSrv;

    ComPtr<ID3D11PixelShader> g_pixelShaders[kShaderCount];
    bool g_shaderOk[kShaderCount] = {};
    int g_currentShader = 0;

    // On-screen label overlay (shown only in --demo recordings, since the
    // recorded video doesn't carry the window title bar text).
    bool g_demoMode = false;
    const int kOverlayW = 980, kOverlayH = 94;
    ComPtr<ID3D11VertexShader> g_uiVs;
    ComPtr<ID3D11PixelShader> g_uiPs;
    ComPtr<ID3D11InputLayout> g_uiInputLayout;
    ComPtr<ID3D11Buffer> g_uiVertexBuffer;
    ComPtr<ID3D11Texture2D> g_uiTexture;
    ComPtr<ID3D11ShaderResourceView> g_uiSrv;
    ComPtr<ID3D11BlendState> g_uiBlendState;
    std::string g_uiCurrentLabel;

    std::wstring GetShadersDir()
    {
        wchar_t path[MAX_PATH];
        GetModuleFileNameW(nullptr, path, MAX_PATH);
        std::wstring exePath(path);
        size_t slash = exePath.find_last_of(L"\\/");
        std::wstring exeDir = (slash == std::wstring::npos) ? L"." : exePath.substr(0, slash);
        // Built exe lives in the project's build folder; shaders live in its Shaders folder.
        return exeDir + L"\\..\\Shaders\\";
    }

    void Fatal(const char* what, HRESULT hr)
    {
        char buf[512];
        snprintf(buf, sizeof(buf), "%s failed (HRESULT 0x%08X)", what, (unsigned)hr);
        // No modal dialog in --demo mode: on CI there's nobody to dismiss it,
        // which would just hang the job instead of failing it.
        if (g_demoMode) fprintf(stderr, "Fatal: %s\n", buf);
        else MessageBoxA(nullptr, buf, "Xbox Shader Demo - fatal error", MB_ICONERROR);
        ExitProcess(1);
    }

    // Compiles one HLSL file's named entry point. Include handling (for
    // PostProcess.hlsli) is resolved automatically relative to the source
    // file by D3D_COMPILE_STANDARD_FILE_INCLUDE.
    ComPtr<ID3DBlob> CompileShader(const std::wstring& fullPath, const char* entry, const char* target)
    {
        ComPtr<ID3DBlob> code, errors;
        // Not using D3DCOMPILE_ENABLE_STRICTNESS: GooeyShader.hlsl declares an
        // unused legacy `sampler2D`, which only compiles in non-strict mode.
        // Left as-is rather than editing the original Xbox shader source.
        HRESULT hr = D3DCompileFromFile(fullPath.c_str(), nullptr, D3D_COMPILE_STANDARD_FILE_INCLUDE,
            entry, target, 0, 0, code.GetAddressOf(), errors.GetAddressOf());
        if (FAILED(hr))
        {
            int narrowLen = WideCharToMultiByte(CP_UTF8, 0, fullPath.c_str(), -1, nullptr, 0, nullptr, nullptr);
            std::string narrowPath(narrowLen > 0 ? narrowLen - 1 : 0, '\0');
            if (narrowLen > 0)
                WideCharToMultiByte(CP_UTF8, 0, fullPath.c_str(), -1, narrowPath.data(), narrowLen, nullptr, nullptr);
            std::string msg = "Compiling " + std::string(entry) + " in " + narrowPath + "\n\n";
            if (errors) msg += (const char*)errors->GetBufferPointer();
            if (g_demoMode) fprintf(stderr, "Shader compile error: %s\n", msg.c_str());
            else MessageBoxA(nullptr, msg.c_str(), "Shader compile error", MB_ICONWARNING);
            return nullptr;
        }
        return code;
    }

    void CreateUiOverlayResources(); // defined below; called at the end of CreateResources

    void CreateResources()
    {
        std::wstring shadersDir = GetShadersDir();

        // Compile the shared vertex shader (identical pass-through in every file; use Spotlight's).
        ComPtr<ID3DBlob> vsBlob = CompileShader(shadersDir + L"SpotlightShader.hlsl", "VS", "vs_5_0");
        if (!vsBlob) Fatal("Compiling shared vertex shader", E_FAIL);
        HRESULT hr = g_device->CreateVertexShader(vsBlob->GetBufferPointer(), vsBlob->GetBufferSize(),
            nullptr, g_vs.GetAddressOf());
        if (FAILED(hr)) Fatal("CreateVertexShader", hr);

        D3D11_INPUT_ELEMENT_DESC layout[] = {
            { "POSITION", 0, DXGI_FORMAT_R32G32B32A32_FLOAT, 0, 0, D3D11_INPUT_PER_VERTEX_DATA, 0 },
        };
        hr = g_device->CreateInputLayout(layout, 1, vsBlob->GetBufferPointer(), vsBlob->GetBufferSize(),
            g_inputLayout.GetAddressOf());
        if (FAILED(hr)) Fatal("CreateInputLayout", hr);

        // Compile each shader's pixel shader.
        for (int i = 0; i < kShaderCount; ++i)
        {
            ComPtr<ID3DBlob> psBlob = CompileShader(shadersDir + kShaders[i].file, "PS", "ps_5_0");
            if (!psBlob) { g_shaderOk[i] = false; continue; }
            hr = g_device->CreatePixelShader(psBlob->GetBufferPointer(), psBlob->GetBufferSize(),
                nullptr, g_pixelShaders[i].GetAddressOf());
            g_shaderOk[i] = SUCCEEDED(hr);
        }

        // Full-screen quad, clip-space corners; the rasterizer + viewport turn this
        // into screen-space pixel coordinates by the time SV_POSITION reaches the PS,
        // which is what every one of these shaders assumes.
        Vertex verts[4] = {
            { -1.f, -1.f, 0.f, 1.f },
            { -1.f,  1.f, 0.f, 1.f },
            {  1.f, -1.f, 0.f, 1.f },
            {  1.f,  1.f, 0.f, 1.f },
        };
        D3D11_BUFFER_DESC vbDesc{};
        vbDesc.ByteWidth = sizeof(verts);
        vbDesc.Usage = D3D11_USAGE_IMMUTABLE;
        vbDesc.BindFlags = D3D11_BIND_VERTEX_BUFFER;
        D3D11_SUBRESOURCE_DATA vbData{ verts, 0, 0 };
        hr = g_device->CreateBuffer(&vbDesc, &vbData, g_vertexBuffer.GetAddressOf());
        if (FAILED(hr)) Fatal("CreateBuffer (vertex)", hr);

        D3D11_BUFFER_DESC cbDesc{};
        cbDesc.ByteWidth = (UINT)kMaxCBufferBytes;
        cbDesc.Usage = D3D11_USAGE_DYNAMIC;
        cbDesc.BindFlags = D3D11_BIND_CONSTANT_BUFFER;
        cbDesc.CPUAccessFlags = D3D11_CPU_ACCESS_WRITE;
        hr = g_device->CreateBuffer(&cbDesc, nullptr, g_constantBuffer.GetAddressOf());
        if (FAILED(hr)) Fatal("CreateBuffer (constant)", hr);

        D3D11_RASTERIZER_DESC rsDesc{};
        rsDesc.FillMode = D3D11_FILL_SOLID;
        rsDesc.CullMode = D3D11_CULL_NONE;
        g_device->CreateRasterizerState(&rsDesc, g_rasterState.GetAddressOf());

        D3D11_DEPTH_STENCIL_DESC dsDesc{};
        dsDesc.DepthEnable = FALSE;
        dsDesc.StencilEnable = FALSE;
        g_device->CreateDepthStencilState(&dsDesc, g_depthState.GetAddressOf());

        D3D11_SAMPLER_DESC sampDesc{};
        sampDesc.Filter = D3D11_FILTER_MIN_MAG_MIP_LINEAR;
        sampDesc.AddressU = sampDesc.AddressV = sampDesc.AddressW = D3D11_TEXTURE_ADDRESS_CLAMP;
        sampDesc.ComparisonFunc = D3D11_COMPARISON_NEVER;
        sampDesc.MaxLOD = D3D11_FLOAT32_MAX;
        g_device->CreateSamplerState(&sampDesc, g_sampler.GetAddressOf());

        // Procedural placeholder "background capture" for ImageEffectsShader
        // (a soft diagonal gradient, just so there's something to look at).
        const int bgSize = 256;
        std::vector<uint32_t> pixels(bgSize * bgSize);
        for (int y = 0; y < bgSize; ++y)
            for (int x = 0; x < bgSize; ++x)
            {
                float u = (float)x / bgSize, v = (float)y / bgSize;
                uint8_t r = (uint8_t)(16 + 40 * u);
                uint8_t g = (uint8_t)(60 + 80 * (1.0f - v));
                uint8_t b = (uint8_t)(40 + 60 * v);
                pixels[y * bgSize + x] = 0xFF000000u | (b << 16) | (g << 8) | r;
            }
        D3D11_TEXTURE2D_DESC texDesc{};
        texDesc.Width = texDesc.Height = bgSize;
        texDesc.MipLevels = 1;
        texDesc.ArraySize = 1;
        texDesc.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
        texDesc.SampleDesc.Count = 1;
        texDesc.Usage = D3D11_USAGE_IMMUTABLE;
        texDesc.BindFlags = D3D11_BIND_SHADER_RESOURCE;
        D3D11_SUBRESOURCE_DATA texData{ pixels.data(), bgSize * 4, 0 };
        ComPtr<ID3D11Texture2D> bgTex;
        g_device->CreateTexture2D(&texDesc, &texData, bgTex.GetAddressOf());
        g_device->CreateShaderResourceView(bgTex.Get(), nullptr, g_placeholderBgSrv.GetAddressOf());

        // 1x1 black dummy, bound to the extra/ripple slots ImageEffectsShader never
        // samples while every effect is disabled (kept bound just to avoid leaving
        // shader resource slots unset).
        uint32_t black = 0xFF000000u;
        D3D11_TEXTURE2D_DESC smallDesc = texDesc;
        smallDesc.Width = smallDesc.Height = 1;
        D3D11_SUBRESOURCE_DATA smallData{ &black, 4, 0 };
        ComPtr<ID3D11Texture2D> blackTex;
        g_device->CreateTexture2D(&smallDesc, &smallData, blackTex.GetAddressOf());
        g_device->CreateShaderResourceView(blackTex.Get(), nullptr, g_blackSrv.GetAddressOf());

        CreateUiOverlayResources();
    }

    struct UiVertex { float x, y, z, w; float u, v; };

    // Minimal textured-quad shader pair, compiled from inline source (not a
    // file) since this is just UI chrome, not one of the dashboard effects.
    const char* kUiVsSrc =
        "struct VSIn { float4 pos : POSITION; float2 uv : TEXCOORD0; };"
        "struct VSOut { float4 pos : SV_POSITION; float2 uv : TEXCOORD0; };"
        "VSOut VS(VSIn input) { VSOut o; o.pos = input.pos; o.uv = input.uv; return o; }";
    const char* kUiPsSrc =
        "Texture2D tex : register(t0); SamplerState samp : register(s0);"
        "struct VSOut { float4 pos : SV_POSITION; float2 uv : TEXCOORD0; };"
        "float4 PS(VSOut input) : SV_Target { return tex.Sample(samp, input.uv); }";

    float PixelToNdcX(float px) { return (px / (float)kWidth) * 2.0f - 1.0f; }
    float PixelToNdcY(float py) { return 1.0f - (py / (float)kHeight) * 2.0f; }

    void CreateUiOverlayResources()
    {
        ComPtr<ID3DBlob> vsBlob, psBlob, errors;
        D3DCompile(kUiVsSrc, strlen(kUiVsSrc), nullptr, nullptr, nullptr, "VS", "vs_5_0", 0, 0, vsBlob.GetAddressOf(), errors.GetAddressOf());
        g_device->CreateVertexShader(vsBlob->GetBufferPointer(), vsBlob->GetBufferSize(), nullptr, g_uiVs.GetAddressOf());
        D3D11_INPUT_ELEMENT_DESC layout[] = {
            { "POSITION", 0, DXGI_FORMAT_R32G32B32A32_FLOAT, 0, 0,  D3D11_INPUT_PER_VERTEX_DATA, 0 },
            { "TEXCOORD", 0, DXGI_FORMAT_R32G32_FLOAT,       0, 16, D3D11_INPUT_PER_VERTEX_DATA, 0 },
        };
        g_device->CreateInputLayout(layout, 2, vsBlob->GetBufferPointer(), vsBlob->GetBufferSize(), g_uiInputLayout.GetAddressOf());

        D3DCompile(kUiPsSrc, strlen(kUiPsSrc), nullptr, nullptr, nullptr, "PS", "ps_5_0", 0, 0, psBlob.GetAddressOf(), errors.GetAddressOf());
        g_device->CreatePixelShader(psBlob->GetBufferPointer(), psBlob->GetBufferSize(), nullptr, g_uiPs.GetAddressOf());

        // Bottom-left corner placement, with a margin.
        const float x0 = 24.0f, y0 = (float)kHeight - 24.0f - kOverlayH;
        const float x1 = x0 + kOverlayW, y1 = (float)kHeight - 24.0f;
        float left = PixelToNdcX(x0), right = PixelToNdcX(x1);
        float top = PixelToNdcY(y0), bottom = PixelToNdcY(y1);
        UiVertex verts[4] = {
            { left,  bottom, 0, 1,  0, 1 }, // bottom-left
            { left,  top,    0, 1,  0, 0 }, // top-left
            { right, bottom, 0, 1,  1, 1 }, // bottom-right
            { right, top,    0, 1,  1, 0 }, // top-right
        };
        D3D11_BUFFER_DESC vbDesc{};
        vbDesc.ByteWidth = sizeof(verts);
        vbDesc.Usage = D3D11_USAGE_IMMUTABLE;
        vbDesc.BindFlags = D3D11_BIND_VERTEX_BUFFER;
        D3D11_SUBRESOURCE_DATA vbData{ verts, 0, 0 };
        g_device->CreateBuffer(&vbDesc, &vbData, g_uiVertexBuffer.GetAddressOf());

        D3D11_TEXTURE2D_DESC texDesc{};
        texDesc.Width = kOverlayW;
        texDesc.Height = kOverlayH;
        texDesc.MipLevels = 1;
        texDesc.ArraySize = 1;
        texDesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM; // matches a 32bpp GDI DIB byte-for-byte
        texDesc.SampleDesc.Count = 1;
        texDesc.Usage = D3D11_USAGE_DYNAMIC;
        texDesc.BindFlags = D3D11_BIND_SHADER_RESOURCE;
        texDesc.CPUAccessFlags = D3D11_CPU_ACCESS_WRITE;
        g_device->CreateTexture2D(&texDesc, nullptr, g_uiTexture.GetAddressOf());
        g_device->CreateShaderResourceView(g_uiTexture.Get(), nullptr, g_uiSrv.GetAddressOf());

        D3D11_BLEND_DESC blendDesc{};
        blendDesc.RenderTarget[0].BlendEnable = TRUE;
        blendDesc.RenderTarget[0].SrcBlend = D3D11_BLEND_SRC_ALPHA;
        blendDesc.RenderTarget[0].DestBlend = D3D11_BLEND_INV_SRC_ALPHA;
        blendDesc.RenderTarget[0].BlendOp = D3D11_BLEND_OP_ADD;
        blendDesc.RenderTarget[0].SrcBlendAlpha = D3D11_BLEND_ONE;
        blendDesc.RenderTarget[0].DestBlendAlpha = D3D11_BLEND_ZERO;
        blendDesc.RenderTarget[0].BlendOpAlpha = D3D11_BLEND_OP_ADD;
        blendDesc.RenderTarget[0].RenderTargetWriteMask = D3D11_COLOR_WRITE_ENABLE_ALL;
        g_device->CreateBlendState(&blendDesc, g_uiBlendState.GetAddressOf());
    }

    // Redraws the overlay label texture via GDI (a translucent dark plate with
    // white text). Cheap enough to call once whenever the label text changes.
    void UpdateOverlayLabel(const std::string& text)
    {
        if (text == g_uiCurrentLabel) return;
        g_uiCurrentLabel = text;

        BITMAPINFO bmi{};
        bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        bmi.bmiHeader.biWidth = kOverlayW;
        bmi.bmiHeader.biHeight = -kOverlayH; // top-down
        bmi.bmiHeader.biPlanes = 1;
        bmi.bmiHeader.biBitCount = 32;
        bmi.bmiHeader.biCompression = BI_RGB;

        void* bits = nullptr;
        HDC screenDc = GetDC(nullptr);
        HBITMAP dib = CreateDIBSection(screenDc, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
        HDC dc = CreateCompatibleDC(screenDc);
        ReleaseDC(nullptr, screenDc);
        HBITMAP oldBmp = (HBITMAP)SelectObject(dc, dib);

        // Dark plate across the whole overlay (BGRA, matches the texture format).
        // RGB only here - alpha is forced uniformly below, since GDI's own
        // text rendering can't be trusted to leave the alpha channel alone.
        uint32_t* px = (uint32_t*)bits;
        const uint32_t plateColor = 0x000E0E10u; // A=0 (ignored), R=14, G=14, B=16
        for (int i = 0; i < kOverlayW * kOverlayH; ++i) px[i] = plateColor;

        SetBkMode(dc, TRANSPARENT);
        // ANTIALIASED (not CLEARTYPE_QUALITY): ClearType's RGB sub-pixel
        // fringing gets mangled into color smears by the video's 4:2:0 chroma
        // subsampling, which is what made the small corner text unreadable.
        HFONT font = CreateFontA(46, 0, 0, 0, FW_BOLD, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
            OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY, DEFAULT_PITCH, "Segoe UI");
        HFONT oldFont = (HFONT)SelectObject(dc, font);
        RECT textRect{ 24, 0, kOverlayW - 24, kOverlayH };
        SetTextColor(dc, RGB(255, 255, 255));
        DrawTextA(dc, text.c_str(), -1, &textRect, DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);

        SelectObject(dc, oldFont);
        DeleteObject(font);

        // GDI's anti-aliased text rendering zeroes/garbles the alpha byte on
        // glyph pixels (it assumes an opaque RGB surface), which is what made
        // "white" text blend as transparent and pick up the shader's color
        // underneath. Force one uniform, semi-transparent alpha across the
        // whole plate (text included) instead of trusting GDI's alpha output.
        const uint8_t plateAlpha = 190;
        for (int i = 0; i < kOverlayW * kOverlayH; ++i)
            px[i] = (px[i] & 0x00FFFFFFu) | ((uint32_t)plateAlpha << 24);

        D3D11_MAPPED_SUBRESOURCE mapped;
        if (SUCCEEDED(g_context->Map(g_uiTexture.Get(), 0, D3D11_MAP_WRITE_DISCARD, 0, &mapped)))
        {
            const uint8_t* src = (const uint8_t*)bits;
            uint8_t* dstRows = (uint8_t*)mapped.pData;
            size_t srcStride = (size_t)kOverlayW * 4;
            for (int y = 0; y < kOverlayH; ++y)
                memcpy(dstRows + (size_t)y * mapped.RowPitch, src + (size_t)y * srcStride, srcStride);
            g_context->Unmap(g_uiTexture.Get(), 0);
        }

        SelectObject(dc, oldBmp);
        DeleteObject(dib);
        DeleteDC(dc);
    }

    void DrawOverlay()
    {
        g_context->OMSetBlendState(g_uiBlendState.Get(), nullptr, 0xFFFFFFFF);
        UINT stride = sizeof(UiVertex), offset = 0;
        g_context->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP);
        g_context->IASetInputLayout(g_uiInputLayout.Get());
        g_context->IASetVertexBuffers(0, 1, g_uiVertexBuffer.GetAddressOf(), &stride, &offset);
        g_context->VSSetShader(g_uiVs.Get(), nullptr, 0);
        g_context->PSSetShader(g_uiPs.Get(), nullptr, 0);
        g_context->PSSetShaderResources(0, 1, g_uiSrv.GetAddressOf());
        g_context->PSSetSamplers(0, 1, g_sampler.GetAddressOf());
        g_context->Draw(4, 0);
        g_context->OMSetBlendState(nullptr, nullptr, 0xFFFFFFFF);
    }

    void UpdateTitle(); // defined below; used by RunDemoRecording

    void SetColor(float* dst, float r, float g, float b, float a) { dst[0] = r; dst[1] = g; dst[2] = b; dst[3] = a; }

    void FillConstants(int shaderIndex, float t, uint8_t* dst)
    {
        memset(dst, 0, kMaxCBufferBytes);
        float* f = reinterpret_cast<float*>(dst);

        // Accent comes from the currently selected color theme; the rest of
        // the palette (background/neutral tones) stays fixed across themes.
        const ColorTheme& theme = kThemes[g_currentTheme];
        const float accent[4] = { theme.r, theme.g, theme.b, 1.f };
        const float white[4] = { 0.92f, 0.95f, 0.98f, 1.f };
        // Neutral dark grey for everything that is NOT the themed accent
        // (Bar/Ripple/Gooey's non-accent ribbons, Spotlight's dark edge):
        // keeps those elements theme-independent, which reads cleaner than
        // tinting them, per visual feedback on the recorded demo.
        const float darkGrey[4] = { 0.10f, 0.10f, 0.11f, 1.f };
        // Spotlight's mid-tone still picks up a slight accent tint so the
        // glow doesn't look flatly grey; its dark edge stays neutral.
        auto lerp4 = [](const float* a, const float* b, float t, float* out) {
            for (int i = 0; i < 4; ++i) out[i] = a[i] + (b[i] - a[i]) * t;
        };
        float spotMid[4];
        lerp4(white, accent, 0.35f, spotMid);

        switch (kShaders[shaderIndex].cbufferKind)
        {
        case 0: // Spotlight: time, pad x3, colors[3]
            f[0] = t;
            memcpy(&f[4], accent, 16);
            memcpy(&f[8], spotMid, 16);
            memcpy(&f[12], darkGrey, 16);
            break;
        case 1: // TwoColor: time, pad x3, defaultColor, themeColor
            f[0] = t;
            memcpy(&f[4], accent, 16);
            memcpy(&f[8], darkGrey, 16);
            break;
        case 2: // TimeOnly
            f[0] = t;
            break;
        case 3: // LightMote: time, resX, resY, isIdle, defaultColor
            f[0] = t; f[1] = (float)kWidth; f[2] = (float)kHeight; f[3] = 0.0f;
            memcpy(&f[4], accent, 16);
            break;
        case 4: // Wave: time, pad x3, defaultColor, bandColors[5]
        {
            // All 5 bands use the same theme accent (shader applies its own
            // per-band gradient/timing multiplier) - the real dashboard wave
            // is monochromatic, not rainbow-banded.
            f[0] = t;
            memcpy(&f[4], darkGrey, 16);
            for (int b = 0; b < 5; ++b) memcpy(&f[8 + b * 4], accent, 16);
            break;
        }
        case 5: // ImageEffects: all effects disabled -> buffer stays all-zero.
        default:
            break;
        }
    }

    void Render(float t, UINT presentSyncInterval = 1)
    {
        float clearColor[4] = { 0.02f, 0.02f, 0.03f, 1.f };
        g_context->OMSetRenderTargets(1, g_rtv.GetAddressOf(), nullptr);
        g_context->ClearRenderTargetView(g_rtv.Get(), clearColor);

        if (!g_shaderOk[g_currentShader])
        {
            g_swapChain->Present(1, 0);
            return;
        }

        D3D11_MAPPED_SUBRESOURCE mapped;
        if (SUCCEEDED(g_context->Map(g_constantBuffer.Get(), 0, D3D11_MAP_WRITE_DISCARD, 0, &mapped)))
        {
            FillConstants(g_currentShader, t, (uint8_t*)mapped.pData);
            g_context->Unmap(g_constantBuffer.Get(), 0);
        }

        D3D11_VIEWPORT vp{ 0, 0, (float)kWidth, (float)kHeight, 0, 1 };
        g_context->RSSetViewports(1, &vp);
        g_context->RSSetState(g_rasterState.Get());
        g_context->OMSetDepthStencilState(g_depthState.Get(), 0);

        UINT stride = sizeof(Vertex), offset = 0;
        g_context->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP);
        g_context->IASetInputLayout(g_inputLayout.Get());
        g_context->IASetVertexBuffers(0, 1, g_vertexBuffer.GetAddressOf(), &stride, &offset);

        g_context->VSSetShader(g_vs.Get(), nullptr, 0);
        g_context->PSSetShader(g_pixelShaders[g_currentShader].Get(), nullptr, 0);
        g_context->PSSetConstantBuffers(0, 1, g_constantBuffer.GetAddressOf());

        if (kShaders[g_currentShader].needsTextures)
        {
            ID3D11ShaderResourceView* srvs[10] = {
                g_placeholderBgSrv.Get(),
                g_blackSrv.Get(), g_blackSrv.Get(), g_blackSrv.Get(), g_blackSrv.Get(),
                g_blackSrv.Get(), g_blackSrv.Get(), g_blackSrv.Get(), g_blackSrv.Get(),
                g_blackSrv.Get(),
            };
            g_context->PSSetShaderResources(0, 10, srvs);
            g_context->PSSetSamplers(0, 1, g_sampler.GetAddressOf());
        }

        g_context->Draw(4, 0);

        if (g_demoMode) DrawOverlay();

        g_swapChain->Present(presentSyncInterval, 0);
    }

    // ---- Demo mode: cycles every shader (and every color theme, for the
    // shaders that take one) and pipes raw BGRA frames into ffmpeg to
    // produce an MP4 showcase video. ----

    struct DemoClip { int shaderIndex; int themeIndex; float durationSec; };

    const int kDemoFps = 30;
    const float kDemoThemedClipSec = 1.0f;   // per theme, for shaders that support one
    const float kDemoPlainClipSec = 2.5f;    // for shaders with no theme color (DashOG, ImageEffects)

    std::vector<DemoClip> BuildDemoSchedule()
    {
        std::vector<DemoClip> clips;
        for (int s = 0; s < kShaderCount; ++s)
        {
            int kind = kShaders[s].cbufferKind;
            if (kind == 5) continue; // ImageEffects: compositor with no real animated effect to show standalone
            bool themed = (kind != 2); // DashOG ignores the accent color
            if (themed)
            {
                for (int th = 0; th < kThemeCount; ++th)
                    clips.push_back({ s, th, kDemoThemedClipSec });
            }
            else
            {
                clips.push_back({ s, 0, kDemoPlainClipSec });
            }
        }
        return clips;
    }

    // Pumps the window's message queue without blocking, so Windows doesn't
    // mark it as "not responding" during the (possibly long) capture loop.
    // Returns false if the user closed the window, to abort the recording.
    bool PumpMessagesNonBlocking()
    {
        MSG msg{};
        while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE))
        {
            if (msg.message == WM_QUIT) return false;
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        return true;
    }

    // Runs the full demo schedule, writing an MP4 to outputPath via a piped
    // ffmpeg process (must be on PATH). Returns true on success.
    bool RunDemoRecording(const std::wstring& outputPath)
    {
        ComPtr<ID3D11Texture2D> backBuffer;
        g_swapChain->GetBuffer(0, IID_PPV_ARGS(backBuffer.GetAddressOf()));

        D3D11_TEXTURE2D_DESC stagingDesc{};
        stagingDesc.Width = kWidth;
        stagingDesc.Height = kHeight;
        stagingDesc.MipLevels = 1;
        stagingDesc.ArraySize = 1;
        stagingDesc.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
        stagingDesc.SampleDesc.Count = 1;
        stagingDesc.Usage = D3D11_USAGE_STAGING;
        stagingDesc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
        ComPtr<ID3D11Texture2D> staging;
        if (FAILED(g_device->CreateTexture2D(&stagingDesc, nullptr, staging.GetAddressOf())))
            return false;

        SECURITY_ATTRIBUTES sa{ sizeof(sa), nullptr, TRUE };
        HANDLE pipeRead = nullptr, pipeWrite = nullptr;
        if (!CreatePipe(&pipeRead, &pipeWrite, &sa, 1 << 20)) return false;
        SetHandleInformation(pipeWrite, HANDLE_FLAG_INHERIT, 0); // child only inherits the read end

        wchar_t cmd[1024];
        swprintf(cmd, 1024,
            L"ffmpeg -y -f rawvideo -pix_fmt bgra -s %ux%u -r %d -i - "
            L"-c:v libx264 -preset fast -crf 18 -pix_fmt yuv420p \"%s\"",
            kWidth, kHeight, kDemoFps, outputPath.c_str());

        STARTUPINFOW si{ sizeof(si) };
        si.dwFlags = STARTF_USESTDHANDLES;
        si.hStdInput = pipeRead;
        si.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE);
        si.hStdError = GetStdHandle(STD_ERROR_HANDLE);
        PROCESS_INFORMATION pi{};
        BOOL started = CreateProcessW(nullptr, cmd, nullptr, nullptr, TRUE, 0, nullptr, nullptr, &si, &pi);
        CloseHandle(pipeRead);
        if (!started)
        {
            CloseHandle(pipeWrite);
            fprintf(stderr, "Couldn't launch ffmpeg. Make sure ffmpeg.exe is on PATH.\n");
            return false;
        }

        std::vector<DemoClip> schedule = BuildDemoSchedule();
        std::vector<uint8_t> rowBuffer(kWidth * 4);
        float virtualTime = 0.0f;
        const float dt = 1.0f / kDemoFps;
        bool aborted = false;

        for (size_t clipIndex = 0; clipIndex < schedule.size() && !aborted; ++clipIndex)
        {
            const DemoClip& clip = schedule[clipIndex];
            g_currentShader = clip.shaderIndex;
            g_currentTheme = clip.themeIndex;

            char title[320];
            snprintf(title, sizeof(title), "Recording demo...  [clip %zu/%zu] %s - %s",
                clipIndex + 1, schedule.size(), kShaders[clip.shaderIndex].name,
                kThemes[clip.themeIndex].name);
            SetWindowTextA(g_hwnd, title);

            bool themed = (kShaders[clip.shaderIndex].cbufferKind != 2 && kShaders[clip.shaderIndex].cbufferKind != 5);
            char label[256];
            if (themed)
                snprintf(label, sizeof(label), "%s  -  Theme: %s", kShaders[clip.shaderIndex].name, kThemes[clip.themeIndex].name);
            else
                snprintf(label, sizeof(label), "%s", kShaders[clip.shaderIndex].name);
            UpdateOverlayLabel(label);

            int frameCount = (int)(clip.durationSec * kDemoFps);
            for (int f = 0; f < frameCount; ++f)
            {
                if (!PumpMessagesNonBlocking()) { aborted = true; break; }

                Render(virtualTime, 0);
                virtualTime += dt;

                g_context->CopyResource(staging.Get(), backBuffer.Get());
                D3D11_MAPPED_SUBRESOURCE mapped;
                if (SUCCEEDED(g_context->Map(staging.Get(), 0, D3D11_MAP_READ, 0, &mapped)))
                {
                    const uint8_t* src = (const uint8_t*)mapped.pData;
                    DWORD written;
                    for (UINT y = 0; y < kHeight; ++y)
                    {
                        if (!WriteFile(pipeWrite, src + (size_t)y * mapped.RowPitch, kWidth * 4, &written, nullptr))
                        {
                            aborted = true;
                            break;
                        }
                    }
                    g_context->Unmap(staging.Get(), 0);
                }
                if (aborted) break;
            }
        }

        CloseHandle(pipeWrite); // signals EOF to ffmpeg's stdin
        if (!aborted)
            WaitForSingleObject(pi.hProcess, INFINITE);
        CloseHandle(pi.hProcess);
        CloseHandle(pi.hThread);

        if (aborted)
        {
            SetWindowTextA(g_hwnd, "Demo recording cancelled");
            return false;
        }

        int narrowLen = WideCharToMultiByte(CP_UTF8, 0, outputPath.c_str(), -1, nullptr, 0, nullptr, nullptr);
        std::string narrowPath(narrowLen > 0 ? narrowLen - 1 : 0, '\0');
        if (narrowLen > 0)
            WideCharToMultiByte(CP_UTF8, 0, outputPath.c_str(), -1, narrowPath.data(), narrowLen, nullptr, nullptr);
        // printf, not MessageBoxA: this runs unattended on CI, where a modal
        // dialog would just hang the job with nobody to dismiss it.
        printf("Demo video saved to: %s\n", narrowPath.c_str());
        fflush(stdout);

        g_currentShader = 0;
        g_currentTheme = 0;
        UpdateTitle();
        return true;
    }

    void UpdateTitle()
    {
        char title[320];
        snprintf(title, sizeof(title), "Xbox One Dashboard Shader Demo  -  [%d/%d] %s%s  -  Theme: %s  (Left/Right or 1-8: shader, Up/Down: theme, Esc: quit)",
            g_currentShader + 1, kShaderCount, kShaders[g_currentShader].name,
            g_shaderOk[g_currentShader] ? "" : "  (FAILED TO COMPILE)",
            kThemes[g_currentTheme].name);
        SetWindowTextA(g_hwnd, title);
    }

    LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam)
    {
        switch (msg)
        {
        case WM_DESTROY:
            PostQuitMessage(0);
            return 0;
        case WM_KEYDOWN:
            switch (wParam)
            {
            case VK_ESCAPE:
                PostQuitMessage(0);
                return 0;
            case VK_LEFT:
                g_currentShader = (g_currentShader - 1 + kShaderCount) % kShaderCount;
                UpdateTitle();
                return 0;
            case VK_RIGHT:
                g_currentShader = (g_currentShader + 1) % kShaderCount;
                UpdateTitle();
                return 0;
            case VK_UP:
                g_currentTheme = (g_currentTheme - 1 + kThemeCount) % kThemeCount;
                UpdateTitle();
                return 0;
            case VK_DOWN:
                g_currentTheme = (g_currentTheme + 1) % kThemeCount;
                UpdateTitle();
                return 0;
            default:
                if (wParam >= '1' && wParam <= '0' + kShaderCount)
                {
                    g_currentShader = (int)(wParam - '1');
                    UpdateTitle();
                    return 0;
                }
                break;
            }
            break;
        }
        return DefWindowProcW(hwnd, msg, wParam, lParam);
    }
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, LPWSTR cmdLine, int)
{
    bool demoMode = cmdLine && wcsstr(cmdLine, L"--demo") != nullptr;
    g_demoMode = demoMode;

    WNDCLASSEXW wc{ sizeof(wc) };
    wc.lpfnWndProc = WndProc;
    wc.hInstance = instance;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hIcon = LoadIconW(instance, MAKEINTRESOURCEW(IDI_ICON1));
    wc.hIconSm = (HICON)LoadImageW(instance, MAKEINTRESOURCEW(IDI_ICON1), IMAGE_ICON, 16, 16, LR_DEFAULTCOLOR);
    wc.lpszClassName = L"XboxShaderDemo";
    RegisterClassExW(&wc);

    RECT rect{ 0, 0, (LONG)kWidth, (LONG)kHeight };
    DWORD style = WS_OVERLAPPEDWINDOW & ~(WS_THICKFRAME | WS_MAXIMIZEBOX);
    AdjustWindowRect(&rect, style, FALSE);
    g_hwnd = CreateWindowExW(0, wc.lpszClassName, L"Xbox One Dashboard Shader Demo", style,
        CW_USEDEFAULT, CW_USEDEFAULT, rect.right - rect.left, rect.bottom - rect.top,
        nullptr, nullptr, instance, nullptr);

    DXGI_SWAP_CHAIN_DESC scDesc{};
    scDesc.BufferDesc.Width = kWidth;
    scDesc.BufferDesc.Height = kHeight;
    scDesc.BufferDesc.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
    scDesc.BufferDesc.RefreshRate.Numerator = 60;
    scDesc.BufferDesc.RefreshRate.Denominator = 1;
    scDesc.SampleDesc.Count = 1;
    scDesc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    scDesc.BufferCount = 2;
    scDesc.OutputWindow = g_hwnd;
    scDesc.Windowed = TRUE;
    scDesc.SwapEffect = DXGI_SWAP_EFFECT_DISCARD;

    D3D_FEATURE_LEVEL requested = D3D_FEATURE_LEVEL_11_0, got;
    UINT flags = 0;
#ifdef _DEBUG
    flags |= D3D11_CREATE_DEVICE_DEBUG;
#endif
    HRESULT hr = D3D11CreateDeviceAndSwapChain(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, flags,
        &requested, 1, D3D11_SDK_VERSION, &scDesc, g_swapChain.GetAddressOf(), g_device.GetAddressOf(),
        &got, g_context.GetAddressOf());
    if (FAILED(hr))
    {
        // No GPU adapter (e.g. a CI runner): fall back to the WARP software
        // rasterizer so --demo recording still works headlessly.
        hr = D3D11CreateDeviceAndSwapChain(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, flags,
            &requested, 1, D3D11_SDK_VERSION, &scDesc, g_swapChain.GetAddressOf(), g_device.GetAddressOf(),
            &got, g_context.GetAddressOf());
    }
    if (FAILED(hr)) Fatal("D3D11CreateDeviceAndSwapChain", hr);

    ComPtr<ID3D11Texture2D> backBuffer;
    g_swapChain->GetBuffer(0, IID_PPV_ARGS(backBuffer.GetAddressOf()));
    g_device->CreateRenderTargetView(backBuffer.Get(), nullptr, g_rtv.GetAddressOf());

    CreateResources();
    ApplyModernTitleBar(g_hwnd);
    UpdateTitle();
    ShowWindow(g_hwnd, SW_SHOWNORMAL);

    if (demoMode)
    {
        wchar_t exeDir[MAX_PATH];
        GetModuleFileNameW(nullptr, exeDir, MAX_PATH);
        std::wstring exePath(exeDir);
        size_t slash = exePath.find_last_of(L"\\/");
        std::wstring outPath = (slash == std::wstring::npos ? L"." : exePath.substr(0, slash)) + L"\\demo.mp4";
        bool ok = RunDemoRecording(outPath);
        // Exit right after recording (success or failure) instead of falling
        // into the interactive loop: on CI there's nobody there to close the
        // window, which would otherwise hang the job indefinitely.
        return ok ? 0 : 1;
    }

    auto start = std::chrono::steady_clock::now();
    MSG msg{};
    while (msg.message != WM_QUIT)
    {
        if (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE))
        {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
            continue;
        }
        float t = std::chrono::duration<float>(std::chrono::steady_clock::now() - start).count();
        Render(t);
    }
    return 0;
}

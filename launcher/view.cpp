// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 desmou
//
// The launcher's look. The layout, palette and owner-drawn controls are
// adapted from the Command Mission Recomp launcher (GPL-3.0-only). The
// artwork is drawn here from shapes; the launcher carries no game art.
#define NOMINMAX
#include "view.h"
#include <algorithm>
#include <cmath>
#include <initializer_list>
#include <vector>
#include <objidl.h>
#include <commctrl.h>
#include <gdiplus.h>
#include <dwmapi.h>
#include <uxtheme.h>

namespace launcher_view {
namespace {
using namespace Gdiplus;
constexpr int canvas_w = 1000, canvas_h = 570;
constexpr int left = 322;
constexpr COLORREF background = RGB(9, 19, 33), panel = RGB(13, 28, 44), input = RGB(20, 39, 57);
constexpr COLORREF footer = RGB(15, 31, 47);
constexpr COLORREF white = RGB(234, 244, 249), secondary = RGB(163, 187, 200), cyan = RGB(93, 232, 222);
constexpr COLORREF gold = RGB(255, 189, 85), ink = RGB(23, 27, 33), coral = RGB(245, 96, 100);
constexpr wchar_t hover_prop[] = L"MMV.Hover";
struct Element {
    HWND window;
    Page page;
    int id, x, y, w, h;
};
std::vector<Element> elements;
HWND main_window;
Page page = Page::Home;
Stage stage = Stage::NeedRom;
bool secondary_offered, high_contrast;
int progress_permille;
std::wstring version_line, detail_text, step_text, build_info, edition_line = L"MEGA MAN V (USA)   /   GAME BOY";
int offset_x, offset_y;
double scale = 1, font_scale;
HBRUSH panel_brush, footer_brush;
HFONT body_font, action_font, title_font, heading_font, mono_font;
ULONG_PTR graphics_token;
constexpr float pi = 3.14159265f;

int px(int n) { return static_cast<int>(std::lround(n * scale)); }
RECT place(int x, int y, int w, int h) {
    return {offset_x + px(x), offset_y + px(y), offset_x + px(x + w), offset_y + px(y + h)};
}
COLORREF color(COLORREF normal, int system) { return high_contrast ? GetSysColor(system) : normal; }
Color tint(COLORREF c, BYTE a = 255) { return Color(a, GetRValue(c), GetGValue(c), GetBValue(c)); }

void text(HDC dc, RECT bounds, HFONT font, const wchar_t* value, COLORREF fg,
          UINT flags = DT_LEFT | DT_VCENTER | DT_SINGLELINE) {
    auto old = SelectObject(dc, font);
    SetTextColor(dc, fg);
    SetBkMode(dc, TRANSPARENT);
    DrawTextW(dc, value, -1, &bounds, flags | DT_NOPREFIX);
    SelectObject(dc, old);
}
void print(HDC dc, int x, int y, int w, int h, HFONT font, const wchar_t* value, COLORREF fg) {
    text(dc, place(x, y, w, h), font, value, color(fg, COLOR_WINDOWTEXT), DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
}
void paragraph(HDC dc, int x, int y, int w, int h, const wchar_t* value, COLORREF fg) {
    text(dc, place(x, y, w, h), body_font, value, color(fg, COLOR_WINDOWTEXT), DT_LEFT | DT_TOP | DT_WORDBREAK);
}
void fill(Gdiplus::Graphics& g, const Color& c, float x, float y, float w, float h) {
    SolidBrush b(c);
    g.FillRectangle(&b, x, y, w, h);
}
void line(Gdiplus::Graphics& g, const Color& c, float width, float x, float y, float xx, float yy) {
    Pen pen(c, width);
    g.DrawLine(&pen, x, y, xx, yy);
}
void shape(Gdiplus::Graphics& g, const Color& c, std::initializer_list<PointF> points) {
    SolidBrush b(c);
    g.FillPolygon(&b, points.begin(), static_cast<INT>(points.size()));
}

// The numeral V, cut into flat facets.
void numeral(Gdiplus::Graphics& g, float x, float y, float size) {
    const auto saved = g.Save();
    g.TranslateTransform(x, y);
    g.ScaleTransform(size, size);
    const PointF a(-92, -100), ridge_l(-62, -100), b(-34, -100), notch(0, 2), d(34, -100), ridge_r(64, -100),
        e(92, -100), tip(0, 108), waist_l(-22, 30), waist_r(23, 26);
    shape(g, Color(255, 21, 106, 147), {a, ridge_l, waist_l});
    shape(g, Color(255, 22, 153, 172), {a, waist_l, tip});
    shape(g, Color(255, 119, 249, 235), {ridge_l, b, notch, waist_l});
    shape(g, Color(255, 27, 189, 192), {waist_l, notch, tip});
    shape(g, Color(255, 219, 255, 247), {d, ridge_r, waist_r, notch});
    shape(g, Color(255, 96, 226, 222), {notch, waist_r, tip});
    shape(g, Color(255, 29, 100, 143), {ridge_r, e, tip, waist_r});
    line(g, Color(215, 190, 255, 247), 1.4f, ridge_l.X, ridge_l.Y, waist_l.X, waist_l.Y);
    line(g, Color(190, 146, 255, 251), 1.0f, waist_l.X, waist_l.Y, notch.X, notch.Y);
    line(g, Color(190, 146, 255, 251), 1.0f, notch.X, notch.Y, waist_r.X, waist_r.Y);
    line(g, Color(180, 91, 229, 229), 1.0f, waist_l.X, waist_l.Y, tip.X, tip.Y);
    line(g, Color(180, 91, 229, 229), 1.0f, waist_r.X, waist_r.Y, tip.X, tip.Y);
    g.Restore(saved);
}

// A small world: a disc lit from the upper left, with an optional ring.
void world(Gdiplus::Graphics& g, float x, float y, float r, const Color& lit, const Color& shade, bool ringed) {
    const auto saved = g.Save();
    GraphicsPath disc;
    disc.AddEllipse(x - r, y - r, r * 2, r * 2);
    if (ringed) {
        Pen back(Color(150, 98, 221, 219), std::max(1.0f, r * .12f));
        g.TranslateTransform(x, y);
        g.RotateTransform(-18);
        g.DrawArc(&back, -r * 1.9f, -r * .55f, r * 3.8f, r * 1.1f, 180, 180);
        g.ResetTransform();
        g.Restore(saved);
    }
    const auto clipped = g.Save();
    g.SetClip(&disc, CombineModeIntersect);
    SolidBrush base(shade), light(lit);
    g.FillEllipse(&base, x - r, y - r, r * 2, r * 2);
    g.FillEllipse(&light, x - r * 1.35f, y - r * 1.35f, r * 2.1f, r * 2.1f);
    g.Restore(clipped);
    if (ringed) {
        const auto front = g.Save();
        Pen ring(Color(235, 190, 255, 247), std::max(1.0f, r * .12f));
        g.TranslateTransform(x, y);
        g.RotateTransform(-18);
        g.DrawArc(&ring, -r * 1.9f, -r * .55f, r * 3.8f, r * 1.1f, 0, 180);
        g.Restore(front);
    }
}

void spark(Gdiplus::Graphics& g, float x, float y, float r, BYTE alpha) {
    line(g, Color(alpha, 190, 255, 247), 1, x - r, y, x + r, y);
    line(g, Color(alpha, 190, 255, 247), 1, x, y - r, x, y + r);
}

void input_devices(Gdiplus::Graphics& g) {
    const Color stroke = tint(color(cyan, COLOR_WINDOWTEXT));
    Pen outline(stroke, 2);
    for (float x : {375.f, 661.f}) {
        fill(g, tint(color(input, COLOR_WINDOW)), x, 120, 277, 54);
        line(g, tint(color(RGB(49, 81, 96), COLOR_WINDOWTEXT)), 1, x, 174, x + 277, 174);
    }
    g.DrawRectangle(&outline, 392, 135, 47, 24);
    for (int row = 0; row < 2; ++row)
        for (int col = 0; col < 6; ++col)
            fill(g, stroke, 396.f + col * 6, 139.f + row * 5, 3, 2);
    fill(g, stroke, 405, 152, 21, 2);
    GraphicsPath pad;
    pad.AddBezier(677, 151, 681, 130, 685, 132, 694, 136);
    pad.AddLine(694, 136, 705, 136);
    pad.AddBezier(705, 136, 716, 131, 719, 134, 722, 152);
    pad.AddBezier(722, 152, 723, 161, 717, 161, 709, 152);
    pad.AddLine(709, 152, 691, 152);
    pad.AddBezier(691, 152, 682, 162, 675, 160, 677, 151);
    g.DrawPath(&outline, &pad);
    line(g, stroke, 1.6f, 683, 143, 693, 143);
    line(g, stroke, 1.6f, 688, 139, 688, 147);
    SolidBrush a(stroke);
    g.FillEllipse(&a, 710, 140, 3, 3);
    g.FillEllipse(&a, 715, 144, 3, 3);
}

void hero(Gdiplus::Graphics& g) {
    const auto zone = g.Save();
    g.SetClip(RectF(345, 19, 630, 474));
    LinearGradientBrush wash(RectF(345, 19, 630, 475), Color(255, 14, 36, 53), Color(255, 10, 22, 39), 35.0f);
    g.FillRectangle(&wash, 345, 19, 630, 474);
    for (int x = 345; x < 975; x += 28)
        for (int y = 25; y < 493; y += 28)
            fill(g, Color(68, 86, 136, 148), float(x), float(y), 1.2f, 1.2f);
    // Projection grid and orbit chart behind the numeral.
    for (int x = 115; x < 1240; x += 55)
        line(g, Color(75, 42, 91, 109), 1, 670.0f + (x - 670) * .26f, 318, float(x), 495);
    for (int y : {331, 350, 378, 415, 458})
        line(g, Color(74, 42, 91, 109), 1, 345, float(y), 975, float(y));
    GraphicsPath halo_path;
    halo_path.AddEllipse(492, 73, 355, 304);
    PathGradientBrush halo(&halo_path);
    halo.SetCenterColor(Color(146, 11, 114, 131));
    Color edge(0, 15, 46, 59);
    INT count = 1;
    halo.SetSurroundColors(&edge, &count);
    g.FillPath(&halo, &halo_path);

    const float cx = 667, cy = 218;
    Pen ring(Color(172, 42, 110, 128), 1.25f), light(Color(210, 98, 221, 219), 2.3f),
        red(Color(235, 245, 91, 95), 3);
    for (int i = 0; i < 60; ++i) {
        const float a = i * pi / 30, length = i % 5 == 0 ? 9.0f : 3.0f;
        const float cs = std::cos(a), sn = std::sin(a);
        line(g, Color(i % 5 == 0 ? 160 : 70, 72, 149, 161), 1, cx + cs * 150, cy + sn * 150,
             cx + cs * (150 + length), cy + sn * (150 + length));
    }
    // The far half of each orbit passes behind the numeral, the near half in front.
    auto orbit = [&](bool near_half) {
        const auto saved = g.Save();
        g.TranslateTransform(cx, cy);
        g.RotateTransform(-18);
        const float from = near_half ? 0.f : 180.f;
        g.DrawArc(&ring, -205.f, -86.f, 410.f, 172.f, from, 180.f);
        g.DrawArc(&ring, -252.f, -118.f, 504.f, 236.f, from, 180.f);
        if (near_half) {
            g.DrawArc(&light, -209.f, -90.f, 418.f, 180.f, 128, 34);
            g.DrawArc(&red, -209.f, -90.f, 418.f, 180.f, 20, 12);
        }
        g.Restore(saved);
    };
    orbit(false);
    world(g, 851, 133, 17, Color(255, 119, 249, 235), Color(255, 21, 106, 147), true);
    world(g, 513, 141, 8, Color(255, 219, 255, 247), Color(255, 22, 153, 172), false);
    numeral(g, cx, cy, .98f);
    orbit(true);
    world(g, 479, 285, 12, Color(255, 255, 209, 123), Color(255, 190, 110, 52), false);
    world(g, 823, 296, 7, Color(255, 245, 131, 133), Color(255, 150, 52, 72), false);
    spark(g, 412, 86, 5, 200);
    spark(g, 918, 232, 4, 170);
    spark(g, 618, 96, 3, 150);
    spark(g, 900, 78, 3, 140);
    line(g, Color(180, 104, 215, 217), 1, 866, 120, 894, 96);
    line(g, Color(180, 104, 215, 217), 1, 894, 96, 925, 96);
    fill(g, Color(252, 126, 231, 224), 923, 94, 4, 4);
    line(g, Color(150, 94, 155, 180), 1, 470, 295, 441, 322);
    line(g, Color(150, 94, 155, 180), 1, 441, 322, 414, 322);
    g.Restore(zone);
}

void frame(Gdiplus::Graphics& g) {
    Color edge = tint(color(RGB(44, 68, 88), COLOR_WINDOWTEXT)), accent = tint(color(cyan, COLOR_HIGHLIGHT));
    fill(g, tint(color(panel, COLOR_WINDOW)), 345, 19, 630, 474);
    if (page == Page::Home && !high_contrast)
        hero(g);
    Pen outline(edge, 1);
    g.DrawRectangle(&outline, 345, 19, 630, 474);
    line(g, accent, 2, 345, 41, 345, 19);
    line(g, accent, 2, 345, 19, 386, 19);
    line(g, edge, 1, 956, 493, 975, 474);
    if (page != Page::Home)
        line(g, edge, 1, 373, 103, 947, 103);
    if (page == Page::Home && stage == Stage::Building) {
        fill(g, tint(color(input, COLOR_WINDOW)), 375, 478, 574, 4);
        fill(g, tint(color(cyan, COLOR_HIGHLIGHT)), 375, 478, 574.f * progress_permille / 1000, 4);
    }
}
const wchar_t* name_of(Page which) {
    switch (which) {
    case Page::Enhancements:
        return L"Enhancements";
    case Page::Hacks:
        return L"Hacks";
    case Page::Controls:
        return L"Controls";
    case Page::Build:
        return L"Build & saves";
    default:
        return L"";
    }
}
bool active(int id) {
    return (id == Home && page == Page::Home) || (id == Enhancements && page == Page::Enhancements) ||
           (id == Hacks && page == Page::Hacks) || (id == Controls && page == Page::Controls) || (id == Build && page == Page::Build);
}
bool visible(const Element& e) {
    if (e.id == Secondary)
        return secondary_offered;
    return e.page == Page::All || e.page == page;
}

LRESULT CALLBACK hover_proc(HWND h, UINT msg, WPARAM wp, LPARAM lp, UINT_PTR id, DWORD_PTR) {
    if (msg == WM_MOUSEMOVE && !GetPropW(h, hover_prop)) {
        TRACKMOUSEEVENT track{sizeof(track), TME_LEAVE, h, 0};
        if (TrackMouseEvent(&track))
            SetPropW(h, hover_prop, reinterpret_cast<HANDLE>(1));
        InvalidateRect(h, nullptr, FALSE);
    } else if (msg == WM_MOUSELEAVE) {
        RemovePropW(h, hover_prop);
        InvalidateRect(h, nullptr, FALSE);
    } else if (msg == WM_NCDESTROY) {
        RemovePropW(h, hover_prop);
        RemoveWindowSubclass(h, hover_proc, id);
    }
    return DefSubclassProc(h, msg, wp, lp);
}

void refresh_fonts() {
    if (font_scale == scale)
        return;
    auto make = [](const wchar_t* face, int height, int weight, bool italic = false) {
        return CreateFontW(-px(height), 0, 0, 0, weight, italic, FALSE, FALSE, DEFAULT_CHARSET, OUT_DEFAULT_PRECIS,
                           CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, DEFAULT_PITCH, face);
    };
    HFONT old[] = {body_font, action_font, title_font, heading_font, mono_font};
    body_font = make(L"Segoe UI", 15, FW_NORMAL);
    action_font = make(L"Bahnschrift", 19, FW_BOLD);
    title_font = make(L"Segoe UI", 48, FW_BLACK, true);
    heading_font = make(L"Bahnschrift", 31, FW_BOLD);
    mono_font = make(L"Consolas", 14, FW_NORMAL);
    for (auto& e : elements)
        SendMessageW(e.window, WM_SETFONT, reinterpret_cast<WPARAM>(body_font), FALSE);
    for (auto h : old)
        if (h)
            DeleteObject(h);
    font_scale = scale;
}
HWND add(Page which, const wchar_t* cls, const wchar_t* title, int id, DWORD style, int x, int y, int w, int h) {
    HWND child =
        CreateWindowExW(0, cls, title, WS_CHILD | style, 0, 0, 1, 1, main_window,
                        reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)), GetModuleHandleW(nullptr), nullptr);
    if (!child)
        return nullptr;
    elements.push_back({child, which, id, x, y, w, h});
    if (body_font)
        SendMessageW(child, WM_SETFONT, reinterpret_cast<WPARAM>(body_font), FALSE);
    return child;
}
void copy_text(HWND h, std::wstring& value) {
    const int n = GetWindowTextLengthW(h);
    value.resize(n + 1);
    GetWindowTextW(h, value.data(), n + 1);
    value.resize(n);
}

struct Binding {
    const wchar_t* action;
    const wchar_t* keyboard;
    const wchar_t* controller;
};
constexpr Binding bindings[] = {
    {L"Move", L"Arrow keys or W A S D", L"D-pad or left stick"},
    {L"Jump", L"Z or J", L"B"},
    {L"Shoot", L"X or K", L"A"},
    {L"Switch weapon", L"Q / E", L"LB / RB"},
    {L"Start", L"Enter", L"Start"},
    {L"Select", L"Backspace or right Shift", L"Back"},
    {L"Fast forward", L"Tab", L"RT"},
    {L"Save / load state", L"F5 / F8", L"X / Y"},
    {L"Settings", L"F10", L"Left stick click"},
};

void draw_surface(HDC dc) {
    {
        Gdiplus::Graphics g(dc);
        g.Clear(tint(color(background, COLOR_WINDOW)));
        g.TranslateTransform(float(offset_x), float(offset_y));
        g.ScaleTransform(float(scale), float(scale));
        g.SetSmoothingMode(SmoothingModeAntiAlias);
        g.SetInterpolationMode(InterpolationModeHighQualityBicubic);
        if (!high_contrast) {
            LinearGradientBrush side(RectF(0, 0, left, 512), Color(255, 20, 45, 62), Color(255, 12, 24, 40),
                                     72.0f);
            g.FillRectangle(&side, 0, 0, left, 512);
            shape(g, Color(255, 21, 45, 63), {{0, 0}, {202, 0}, {0, 199}});
            for (int n = 0; n < 4; ++n)
                line(g, Color(110, 53, 93, 111), 1, 7 + n * 18.f, 0, 0, 7 + n * 18.f);
        }
        line(g, tint(color(RGB(43, 68, 85), COLOR_WINDOWTEXT)), 1, left, 0, left, 512);
        fill(g, tint(color(cyan, COLOR_HIGHLIGHT)), 29, 31, 30, 3);
        fill(g, tint(color(coral, COLOR_WINDOWTEXT)), 63, 31, 15, 3);
        frame(g);
        if (page == Page::Controls)
            input_devices(g);
        fill(g, tint(color(footer, COLOR_WINDOW)), 0, 512, canvas_w, 58);
        line(g, tint(color(RGB(50, 77, 91), COLOR_WINDOWTEXT)), 1, 0, 512, canvas_w, 512);
        fill(g, tint(color(stage == Stage::Ready ? cyan : stage == Stage::Failed ? coral : gold, COLOR_HIGHLIGHT)),
             28, 535, 7, 7);
    }
    print(dc, 29, 40, 260, 22, action_font, L"GAME BOY", cyan);
    print(dc, 25, 66, 291, 53, title_font, L"MEGA", white);
    print(dc, 25, 108, 291, 53, title_font, L"MAN V", white);
    print(dc, 30, 169, 264, 19, mono_font, version_line.c_str(), secondary);
    if (page == Page::Home) {
        print(dc, 375, 36, 400, 25, mono_font, edition_line.c_str(), cyan);
        const wchar_t* heading = stage == Stage::Ready      ? L"Ready to play"
                                 : stage == Stage::Building ? L"Building the game"
                                 : stage == Stage::Outdated ? L"Game update"
                                 : stage == Stage::Failed   ? L"Setup stopped"
                                                            : L"ROM setup";
        print(dc, 374, 407, 577, 38, heading_font, heading, white);
        print(dc, 375, 450, 574, 23, body_font, (stage == Stage::Building ? step_text : detail_text).c_str(), secondary);
    } else {
        print(dc, 374, 49, 554, 45, heading_font, name_of(page), white);
    }
    if (page == Page::Enhancements) {
        paragraph(dc, 399, 142, 540, 40, L"Draws every sprite on a scanline. The Game Boy shows only the first ten, which makes sprites flicker.", secondary);
        paragraph(dc, 399, 214, 540, 40, L"Stops the game dropping frames when a scene is busy. Loading between scenes is also shorter.", secondary);
        paragraph(dc, 399, 286, 540, 40, L"Saves your progress as it changes. To continue, choose PASS WORD on the title screen: the grid is already filled in, so press Start.", secondary);
        paragraph(dc, 399, 358, 540, 40, L"Shakes your controller when Mega Man is hit or destroyed, when he fires a charged shot or hits a boss, and when an enemy or a boss is destroyed.", secondary);
        paragraph(dc, 376, 426, 560, 40, L"No sprite flicker, No slowdown, Rumble and its strength can also be changed during play: press F10.", secondary);
    } else if (page == Page::Hacks) {
        // Credits: each hack is named with its authors, as they name themselves.
        paragraph(dc, 399, 138, 540, 40, L"Mega Man World 5 DX, the Game Boy Color colorization by Kensu William and Marc Max. Tick it and choose their patch file, mmw5dx_v1_6_2.bps.", secondary);
        paragraph(dc, 399, 218, 540, 132, L"Mega Man World 5: Mega Buster Restoration by Tony Jih (tonyjih), with the Mega Buster Mk II icon and fully charged shot palette by Kensuyjin33. Buy the Mega Buster Mk II in Dr. Light's Laboratory for 120 P-Chips; Select on the pause menu then switches between the Mega Arm and the Mega Buster. Tick it and choose the patch for the game you play: switch_buster_v201.ips, or switch_buster_dx_v201.ips for Mega Man V DX.", secondary);
        paragraph(dc, 376, 358, 560, 40, L"The patch files are not part of this recomp and are not downloaded for you. Get each one from its authors, then tick the hack and choose the file.", secondary);
    } else if (page == Page::Controls) {
        print(dc, 454, 132, 190, 30, action_font, L"Keyboard", white);
        print(dc, 740, 132, 190, 30, action_font, L"Controller", white);
        int y = 188;
        for (const auto& row : bindings) {
            print(dc, 376, y, 116, 24, body_font, row.action, secondary);
            print(dc, 494, y, 158, 24, body_font, row.keyboard, white);
            print(dc, 662, y, 116, 24, body_font, row.action, secondary);
            print(dc, 780, y, 158, 24, body_font, row.controller, white);
            y += 25;
        }
        print(dc, 376, 440, 560, 24, body_font, L"These are the defaults. To change them, press F10 during play.", secondary);
    } else if (page == Page::Build) {
        // One line for the game, and one for the hacks built beside it.
        const size_t split = build_info.find(L'\n');
        const bool hacks = split != std::wstring::npos;
        print(dc, 376, 302, 562, 22, mono_font, build_info.substr(0, split).c_str(), cyan);
        if (hacks) print(dc, 376, 324, 562, 22, mono_font, build_info.substr(split + 1).c_str(), cyan);
        paragraph(dc, 376, hacks ? 356 : 334, 562, 66, L"The game is built on this PC from your own ROM. The build and work folders contain it, so do not share them. Rebuild after updating to a new version; your saves are kept.", secondary);
    }
}
} // namespace

void enable_dpi() {
    auto set = reinterpret_cast<BOOL(WINAPI*)(HANDLE)>(
        reinterpret_cast<void*>(GetProcAddress(GetModuleHandleW(L"user32.dll"), "SetProcessDpiAwarenessContext")));
    if (!set || !set(reinterpret_cast<HANDLE>(static_cast<INT_PTR>(-4)))) // per-monitor aware, version 2
        SetProcessDPIAware();
}
int window_dpi(HWND window) {
    auto get = reinterpret_cast<UINT(WINAPI*)(HWND)>(
        reinterpret_cast<void*>(GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForWindow")));
    if (window && get)
        return get(window);
    HDC dc = GetDC(window);
    int dpi = dc ? GetDeviceCaps(dc, LOGPIXELSX) : 96;
    if (dc)
        ReleaseDC(window, dc);
    return dpi;
}
RECT initial_bounds(DWORD style) {
    POINT cursor{};
    GetCursorPos(&cursor);
    HMONITOR screen = MonitorFromPoint(cursor, MONITOR_DEFAULTTOPRIMARY);
    MONITORINFO monitor{sizeof(monitor)};
    GetMonitorInfoW(screen, &monitor);
    const RECT work = monitor.rcWork;
    UINT dpi = window_dpi(nullptr);
    if (HMODULE shcore = LoadLibraryW(L"shcore.dll")) {
        auto monitor_dpi = reinterpret_cast<HRESULT(WINAPI*)(HMONITOR, int, UINT*, UINT*)>(
            reinterpret_cast<void*>(GetProcAddress(shcore, "GetDpiForMonitor")));
        UINT x = 0, y = 0;
        if (monitor_dpi && monitor_dpi(screen, 0, &x, &y) == S_OK && x)
            dpi = x;
    }
    const double factor = std::min(
        {dpi / 96.0, (work.right - work.left - 24.0) / canvas_w, (work.bottom - work.top - 72.0) / canvas_h});
    RECT r{0, 0, int(canvas_w * factor), int(canvas_h * factor)};
    auto adjust = reinterpret_cast<BOOL(WINAPI*)(LPRECT, DWORD, BOOL, DWORD, UINT)>(
        reinterpret_cast<void*>(GetProcAddress(GetModuleHandleW(L"user32.dll"), "AdjustWindowRectExForDpi")));
    if (!adjust || !adjust(&r, style, FALSE, 0, dpi))
        AdjustWindowRectEx(&r, style, FALSE, 0);
    OffsetRect(&r, work.left + (work.right - work.left - (r.right - r.left)) / 2 - r.left,
               work.top + (work.bottom - work.top - (r.bottom - r.top)) / 2 - r.top);
    return r;
}
void initialize(HWND window, const std::wstring& version) {
    main_window = window;
    version_line = L"RECOMP   /   v" + version;
    GdiplusStartupInput setup;
    GdiplusStartup(&graphics_token, &setup, nullptr);
    theme_changed();
}
void theme_changed() {
    HIGHCONTRASTW flags{sizeof(flags)};
    high_contrast = SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(flags), &flags, 0) &&
                    (flags.dwFlags & HCF_HIGHCONTRASTON);
    BOOL dark = !high_contrast;
    DwmSetWindowAttribute(main_window, 20, &dark, sizeof(dark)); // dark title bar
    if (panel_brush)
        DeleteObject(panel_brush);
    if (footer_brush)
        DeleteObject(footer_brush);
    panel_brush = CreateSolidBrush(color(panel, COLOR_WINDOW));
    footer_brush = CreateSolidBrush(color(footer, COLOR_WINDOW));
    RedrawWindow(main_window, nullptr, nullptr, RDW_INVALIDATE | RDW_ALLCHILDREN);
}
void destroy() {
    for (auto h : {body_font, action_font, title_font, heading_font, mono_font})
        if (h)
            DeleteObject(h);
    for (auto h : {panel_brush, footer_brush})
        if (h)
            DeleteObject(h);
    if (graphics_token)
        GdiplusShutdown(graphics_token);
}
HWND button(Page which, const wchar_t* title, int id, int x, int y, int w, int h) {
    auto child = add(which, L"BUTTON", title, id, BS_OWNERDRAW | WS_TABSTOP, x, y, w, h);
    SetWindowSubclass(child, hover_proc, 1, 0);
    return child;
}
HWND label(Page which, const wchar_t* title, int id, int x, int y, int w, int h) {
    return add(which, L"STATIC", title, id, SS_LEFT | SS_NOPREFIX, x, y, w, h);
}
HWND checkbox(Page which, const wchar_t* title, int id, int x, int y, int w) {
    auto child = add(which, L"BUTTON", title, id, BS_AUTOCHECKBOX | WS_TABSTOP, x, y, w, 28);
    SetWindowTheme(child, L"", L""); // Keep the native checkbox and its keyboard/accessibility behavior.
    return child;
}
HWND radio(Page which, const wchar_t* title, int id, int x, int y, int w) {
    auto child = add(which, L"BUTTON", title, id, BS_RADIOBUTTON | WS_TABSTOP, x, y, w, 28);
    SetWindowTheme(child, L"", L"");
    return child;
}
void layout() {
    if (!main_window)
        return;
    RECT r{};
    GetClientRect(main_window, &r);
    if (!r.right || !r.bottom)
        return;
    scale = std::min(double(r.right) / canvas_w, double(r.bottom) / canvas_h);
    offset_x = (r.right - px(canvas_w)) / 2;
    offset_y = (r.bottom - px(canvas_h)) / 2;
    refresh_fonts();
    for (const auto& e : elements) {
        const RECT p = place(e.x, e.y, e.w, e.h);
        SetWindowPos(e.window, nullptr, p.left, p.top, p.right - p.left, p.bottom - p.top,
                     SWP_NOZORDER | SWP_NOACTIVATE);
        ShowWindow(e.window, visible(e) ? SW_SHOWNA : SW_HIDE);
    }
    RedrawWindow(main_window, nullptr, nullptr, RDW_INVALIDATE | RDW_ALLCHILDREN);
}
void change_page(Page which) {
    page = which;
    layout();
}
Page current_page() { return page; }
void set_stage(Stage next, bool offer_secondary) {
    stage = next;
    secondary_offered = offer_secondary;
    if (stage != Stage::Building)
        progress_permille = 0;
    layout();
}
void set_detail(const std::wstring& value) {
    detail_text = value;
    if (main_window)
        InvalidateRect(main_window, nullptr, FALSE);
}
void set_progress(int permille, const std::wstring& step) {
    progress_permille = std::clamp(permille, 0, 1000);
    if (!step.empty())
        step_text = step;
    if (main_window && page == Page::Home) {
        const RECT band = place(345, 400, 630, 93);
        InvalidateRect(main_window, &band, FALSE);
    }
}
void set_build_info(const std::wstring& value) {
    build_info = value;
    if (main_window)
        InvalidateRect(main_window, nullptr, FALSE);
}
void set_edition(const std::wstring& value) {
    edition_line = value;
    if (main_window)
        InvalidateRect(main_window, nullptr, FALSE);
}
void paint(HDC supplied) {
    PAINTSTRUCT ps{};
    HDC dc = supplied ? supplied : BeginPaint(main_window, &ps);
    RECT r{};
    GetClientRect(main_window, &r);
    if (r.right && r.bottom) {
        HDC image = CreateCompatibleDC(dc);
        HBITMAP pixels = CreateCompatibleBitmap(dc, r.right, r.bottom);
        if (image && pixels) {
            auto old = SelectObject(image, pixels);
            draw_surface(image);
            BitBlt(dc, 0, 0, r.right, r.bottom, image, 0, 0, SRCCOPY);
            SelectObject(image, old);
        } else
            draw_surface(dc);
        if (pixels)
            DeleteObject(pixels);
        if (image)
            DeleteDC(image);
    }
    if (!supplied)
        EndPaint(main_window, &ps);
}

bool draw_item(const DRAWITEMSTRUCT& d) {
    if (d.CtlType != ODT_BUTTON)
        return false;
    RECT r = d.rcItem;
    const bool disabled = (d.itemState & ODS_DISABLED) || !IsWindowEnabled(d.hwndItem);
    const int id = d.CtlID;
    const bool primary = id == Primary;
    const bool nav = id >= Home && id <= Build, current = active(id);
    const bool hover = GetPropW(d.hwndItem, hover_prop) != nullptr, pressed = (d.itemState & ODS_SELECTED) != 0;
    const bool sidebar = nav || primary || id == Secondary;
    const auto bg = color(sidebar ? footer : panel, COLOR_WINDOW);
    const auto fg = disabled  ? color(RGB(135, 155, 170), COLOR_GRAYTEXT)
                    : primary ? color(ink, COLOR_HIGHLIGHTTEXT)
                    : current ? color(cyan, COLOR_HIGHLIGHTTEXT)
                              : color(white, COLOR_WINDOWTEXT);
    const auto accent = disabled  ? color(RGB(41, 59, 74), COLOR_BTNFACE)
                        : primary ? color(pressed ? RGB(238, 162, 64)
                                          : hover ? RGB(255, 209, 123)
                                                  : gold,
                                          COLOR_HIGHLIGHT)
                                  : color(current   ? RGB(24, 67, 80)
                                          : pressed ? RGB(33, 65, 82)
                                          : hover   ? RGB(30, 57, 73)
                                                    : RGB(20, 39, 57),
                                          current ? COLOR_HIGHLIGHT : COLOR_BTNFACE);
    {
        Gdiplus::Graphics g(d.hDC);
        g.SetSmoothingMode(SmoothingModeAntiAlias);
        g.Clear(tint(bg));
        const float w = float(r.right - r.left), h = float(r.bottom - r.top), tip = float(px(11));
        if (primary) {
            shape(g, tint(accent), {{0, 0}, {w, 0}, {w, h - tip}, {w - tip, h}, {0, h}});
            if (!disabled) {
                Pen arrow(tint(fg), float(std::max(1, px(2))));
                const float sx = w - px(30), sy = h / 2;
                g.DrawLine(&arrow, sx - px(5), sy - px(5), sx, sy);
                g.DrawLine(&arrow, sx, sy, sx - px(5), sy + px(5));
            }
        } else if (nav) {
            if (current || hover || pressed)
                fill(g, tint(accent), 0, 0, w, h);
            if (current)
                fill(g, tint(color(cyan, COLOR_HIGHLIGHTTEXT)), 0, float(px(7)), float(px(3)), h - px(14));
            else
                line(g, tint(color(RGB(61, 85, 100), COLOR_GRAYTEXT)), 1, 1, h - 1, w - 1, h - 1);
        } else {
            fill(g, tint(accent), 0, 0, w, h);
            Pen edge(tint(color(RGB(60, 86, 99), COLOR_WINDOWTEXT)), 1);
            g.DrawRectangle(&edge, 0.f, 0.f, w - 1, h - 1);
        }
    }
    std::wstring caption;
    copy_text(d.hwndItem, caption);
    if (nav || primary)
        r.left += px(15);
    text(d.hDC, r, primary ? action_font : body_font, caption.c_str(), fg,
         DT_VCENTER | DT_SINGLELINE | (nav || primary ? DT_LEFT : DT_CENTER));
    if (d.itemState & ODS_FOCUS) {
        RECT focus = d.rcItem;
        InflateRect(&focus, -px(4), -px(4));
        DrawFocusRect(d.hDC, &focus);
    }
    return true;
}
LRESULT colors(HDC dc, HWND h) {
    const bool in_footer = GetDlgCtrlID(h) == Status;
    SetBkMode(dc, OPAQUE);
    SetBkColor(dc, color(in_footer ? footer : panel, COLOR_WINDOW));
    SetTextColor(
        dc, color(IsWindowEnabled(h) ? white : secondary, IsWindowEnabled(h) ? COLOR_WINDOWTEXT : COLOR_GRAYTEXT));
    return reinterpret_cast<LRESULT>(in_footer ? footer_brush : panel_brush);
}
} // namespace launcher_view

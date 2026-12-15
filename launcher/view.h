// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 desmou
//
// The launcher's look: the scaled canvas, the artwork and the owner-drawn
// controls. Adapted from the Command Mission Recomp launcher (GPL-3.0-only).
#pragma once
#include <windows.h>
#include <string>

namespace launcher_view {
enum class Page { Home, Enhancements, Hacks, Controls, Build, All };
enum class Stage { NeedRom, Outdated, Building, Ready, Failed };
// Control ids the view treats specially.
enum Command { Primary = 1, Secondary = 103, Status = 150, Home = 210, Enhancements, Hacks, Controls, Build };

RECT initial_bounds(DWORD style);
void enable_dpi();
int window_dpi(HWND window);
void initialize(HWND window, const std::wstring& version);
void destroy();
void layout();
void change_page(Page page);
Page current_page();
void theme_changed();

// What the Home page and the footer show.
void set_stage(Stage stage, bool offer_secondary);
void set_detail(const std::wstring& text);
void set_progress(int permille, const std::wstring& step);
void set_build_info(const std::wstring& text);
// The line above the Home page: which game Play starts.
void set_edition(const std::wstring& text);

HWND button(Page page, const wchar_t* title, int id, int x, int y, int w, int h);
HWND label(Page page, const wchar_t* title, int id, int x, int y, int w, int h);
HWND checkbox(Page page, const wchar_t* title, int id, int x, int y, int w);
// A radio button; the caller checks one of a set.
HWND radio(Page page, const wchar_t* title, int id, int x, int y, int w);
void paint(HDC supplied = nullptr);
bool draw_item(const DRAWITEMSTRUCT& item);
LRESULT colors(HDC dc, HWND control);
} // namespace launcher_view

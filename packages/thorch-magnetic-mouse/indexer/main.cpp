// SPDX-License-Identifier: GPL-2.0-or-later
// Thorch AT-SPI2 spatial target indexer for magnetic controller mouse.

#include <atspi/atspi.h>
#include <gio/gio.h>
#include <glib-unix.h>
#include <glib.h>

#include <algorithm>
#include <cctype>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <csignal>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <sstream>
#include <string>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>
#include <vector>

namespace
{

constexpr int kMaxDepth = 38;
constexpr int kMaxNodesVisited = 2200;
constexpr int kMaxTargets = 260;
constexpr int kMaxChildrenPerNode = 100;
constexpr int kMaxTopWindows = 64;
constexpr int kWalkBudgetMs = 160;
constexpr int kDebounceMs = 110;
constexpr int kMinReindexGapMs = 450;
constexpr size_t kMaxRxBufBytes = 64 * 1024;
constexpr int64_t kMaxValidCoord = 32768;

enum TargetKind : int {
    KindButton = 0,
    KindTextEntry = 1,
    KindSlider = 2,
    KindListItem = 3,
    KindTabOrMenu = 4,
    KindWrappedLink = 5,
};

struct TargetRect {
    int x = 0;
    int y = 0;
    int w = 0;
    int h = 0;
    int kind = KindButton;
    int priority = 10;
    std::string role;
    std::string label;
};

struct QueryRequest {
    uint64_t seq = 0;
    uint32_t pid = 0;
    int width = 0;
    int height = 0;
    bool isX11 = false;
    std::string caption;
};

struct IndexResult {
    uint64_t seq = 0;
    uint32_t pid = 0;
    int frameW = 0;
    int frameH = 0;
    int coordMode = 0; // 0 = window-local (add KWin clientGeometry.topLeft), 1 = global screen
    std::vector<TargetRect> targets;
};

const char *shortRoleName(AtspiRole role)
{
    switch (role) {
    case ATSPI_ROLE_PUSH_BUTTON:
        return "button";
    case ATSPI_ROLE_TOGGLE_BUTTON:
        return "toggle_button";
    case ATSPI_ROLE_PUSH_BUTTON_MENU:
        return "menu_button";
    case ATSPI_ROLE_CHECK_BOX:
        return "check_box";
    case ATSPI_ROLE_RADIO_BUTTON:
        return "radio_button";
    case ATSPI_ROLE_SWITCH:
        return "switch";
    case ATSPI_ROLE_COMBO_BOX:
        return "combo_box";
    case ATSPI_ROLE_SPIN_BUTTON:
        return "spin_button";
    case ATSPI_ROLE_LINK:
        return "link";
    case ATSPI_ROLE_PAGE_TAB:
        return "page_tab";
    case ATSPI_ROLE_MENU_ITEM:
        return "menu_item";
    case ATSPI_ROLE_CHECK_MENU_ITEM:
        return "check_menu_item";
    case ATSPI_ROLE_RADIO_MENU_ITEM:
        return "radio_menu_item";
    case ATSPI_ROLE_MENU:
        return "menu";
    case ATSPI_ROLE_ENTRY:
        return "entry";
    case ATSPI_ROLE_PASSWORD_TEXT:
        return "password";
    case ATSPI_ROLE_TEXT:
        return "text";
    case ATSPI_ROLE_SLIDER:
        return "slider";
    case ATSPI_ROLE_LIST_ITEM:
        return "list_item";
    case ATSPI_ROLE_TREE_ITEM:
        return "tree_item";
    case ATSPI_ROLE_ICON:
        return "icon";
    case ATSPI_ROLE_TABLE_CELL:
        return "table_cell";
    default:
        return "action";
    }
}

std::string sanitizeField(const char *raw, size_t maxLen = 40)
{
    if (!raw || !*raw) {
        return "-";
    }
    std::string out;
    out.reserve(std::min(std::strlen(raw), maxLen));
    for (const unsigned char *p = reinterpret_cast<const unsigned char *>(raw); *p && out.size() < maxLen; ++p) {
        if (*p == '\n' || *p == '\r' || *p == '\t') {
            out.push_back(' ');
        } else if (*p >= 32 && *p != 0x7f) {
            out.push_back(static_cast<char>(*p));
        }
    }
    // Avoid splitting a multi-byte UTF-8 sequence when truncated at maxLen
    while (!out.empty() && (static_cast<unsigned char>(out.back()) & 0xc0) == 0x80) {
        out.pop_back();
    }
    if (!out.empty() && (static_cast<unsigned char>(out.back()) & 0x80) != 0) {
        const unsigned char lead = static_cast<unsigned char>(out.back());
        if ((lead & 0xe0) == 0xc0 || (lead & 0xf0) == 0xe0 || (lead & 0xf8) == 0xf0) {
            out.pop_back();
        }
    }
    while (!out.empty() && out.back() == ' ') {
        out.pop_back();
    }
    return out.empty() ? "-" : out;
}

bool isTopLevelWindowRole(AtspiRole role)
{
    switch (role) {
    case ATSPI_ROLE_FRAME:
    case ATSPI_ROLE_DIALOG:
    case ATSPI_ROLE_WINDOW:
    case ATSPI_ROLE_ALERT:
    case ATSPI_ROLE_PANEL:
    case ATSPI_ROLE_POPUP_MENU:
    case ATSPI_ROLE_MENU:
        return true;
    default:
        return false;
    }
}

bool classifyRole(AtspiRole role, AtspiStateSet *states, int &kind, int &priority)
{
    switch (role) {
    case ATSPI_ROLE_PUSH_BUTTON: // == ATSPI_ROLE_BUTTON
    case ATSPI_ROLE_TOGGLE_BUTTON:
    case ATSPI_ROLE_PUSH_BUTTON_MENU:
    case ATSPI_ROLE_CHECK_BOX:
    case ATSPI_ROLE_RADIO_BUTTON:
    case ATSPI_ROLE_SWITCH:
    case ATSPI_ROLE_COMBO_BOX:
    case ATSPI_ROLE_SPIN_BUTTON:
    case ATSPI_ROLE_LINK:
        kind = KindButton;
        priority = 20;
        return true;

    case ATSPI_ROLE_PAGE_TAB:
    case ATSPI_ROLE_MENU_ITEM:
    case ATSPI_ROLE_CHECK_MENU_ITEM:
    case ATSPI_ROLE_RADIO_MENU_ITEM:
    case ATSPI_ROLE_MENU:
        kind = KindTabOrMenu;
        priority = 18;
        return true;

    case ATSPI_ROLE_ENTRY:
    case ATSPI_ROLE_PASSWORD_TEXT:
        kind = KindTextEntry;
        priority = 16;
        return true;

    case ATSPI_ROLE_TEXT:
        if (states && atspi_state_set_contains(states, ATSPI_STATE_EDITABLE)) {
            kind = KindTextEntry;
            priority = 15;
            return true;
        }
        return false;

    case ATSPI_ROLE_SLIDER:
        kind = KindSlider;
        priority = 16;
        return true;

    case ATSPI_ROLE_LIST_ITEM:
    case ATSPI_ROLE_TREE_ITEM:
    case ATSPI_ROLE_ICON:
        kind = KindListItem;
        priority = 12;
        return true;

    case ATSPI_ROLE_TABLE_CELL:
        if (states && (atspi_state_set_contains(states, ATSPI_STATE_FOCUSABLE) ||
                       atspi_state_set_contains(states, ATSPI_STATE_SELECTABLE))) {
            kind = KindListItem;
            priority = 10;
            return true;
        }
        return false;

    default:
        return false;
    }
}

bool isSaneExtent(int x, int y, int w, int h)
{
    return x >= -kMaxValidCoord && x <= kMaxValidCoord &&
           y >= -kMaxValidCoord && y <= kMaxValidCoord &&
           w >= 6 && w <= kMaxValidCoord &&
           h >= 6 && h <= kMaxValidCoord;
}

bool rectIntersectsFrame(int x, int y, int w, int h, int fw, int fh)
{
    if (!isSaneExtent(x, y, w, h)) {
        return false;
    }
    if (fw <= 0 || fh <= 0) {
        return true;
    }
    const int64_t margin = 12;
    const int64_t ix = x;
    const int64_t iy = y;
    const int64_t ifw = fw;
    const int64_t ifh = fh;
    // Reject off-screen items and hidden negative-origin ghost buttons (e.g. Firefox y=-8 titlebar)
    if (ix < -4 || iy < -4 || ix > ifw + margin || iy > ifh + margin) {
        return false;
    }
    // Reject full-window background containers or giant post-card wrappers that cover most of the viewport
    if (w >= static_cast<int>(fw * 0.55) && h >= static_cast<int>(fh * 0.65)) {
        return false;
    }
    return true;
}

bool normalizeRectToWindow(AtspiComponent *comp,
                           int frameScrX,
                           int frameScrY,
                           int frameW,
                           int frameH,
                           bool isX11,
                           bool isQtToolkit,
                           int &outX,
                           int &outY,
                           int &outW,
                           int &outH)
{
    GError *err = nullptr;
    AtspiRect *wr = atspi_component_get_extents(comp, ATSPI_COORD_TYPE_WINDOW, &err);
    if (err) {
        g_clear_error(&err);
    }

    if (wr && isSaneExtent(wr->x, wr->y, wr->width, wr->height)) {
        if (rectIntersectsFrame(wr->x, wr->y, wr->width, wr->height, frameW, frameH)) {
            outX = wr->x;
            outY = wr->y;
            outW = wr->width;
            outH = wr->height;
            g_free(wr);
            return true;
        }
    }

    // Only pay for a second SCREEN-coordinate D-Bus round-trip when either:
    //  (a) WINDOW extents were unavailable, or
    //  (b) a Wayland Qt6/Kirigami window sits on a non-zero output origin (e.g. DSI-1 at 170,540),
    //      where Qt's QQuickWidget subtree erroneously subtracts the QScreen origin in CoordType.WINDOW.
    // Restricting this fallback strictly to Qt avoids turning scrolled-off Firefox/GTK4 widgets
    // into phantom targets on secondary displays.
    const bool needScreenFallback = !wr ||
                                    (isQtToolkit && !isX11 && (frameScrX != 0 || frameScrY != 0));
    if (!needScreenFallback) {
        g_free(wr);
        return false;
    }

    AtspiRect *sr = atspi_component_get_extents(comp, ATSPI_COORD_TYPE_SCREEN, &err);
    if (err) {
        g_clear_error(&err);
    }

    bool ok = false;
    if (sr && isSaneExtent(sr->x, sr->y, sr->width, sr->height)) {
        if (isQtToolkit && !isX11 && (frameScrX != 0 || frameScrY != 0) &&
            rectIntersectsFrame(sr->x, sr->y, sr->width, sr->height, frameW, frameH)) {
            // Confirm Qt's characteristic -frameScr shift when WINDOW extents were present
            const bool shiftedSignature = !wr ||
                                          (std::abs((static_cast<int64_t>(sr->x) - wr->x) - frameScrX) <= 16 &&
                                           std::abs((static_cast<int64_t>(sr->y) - wr->y) - frameScrY) <= 16);
            if (shiftedSignature) {
                outX = sr->x;
                outY = sr->y;
                outW = sr->width;
                outH = sr->height;
                ok = true;
            }
        }
        if (!ok) {
            const int64_t rx64 = static_cast<int64_t>(sr->x) - frameScrX;
            const int64_t ry64 = static_cast<int64_t>(sr->y) - frameScrY;
            if (rx64 >= -kMaxValidCoord && rx64 <= kMaxValidCoord &&
                ry64 >= -kMaxValidCoord && ry64 <= kMaxValidCoord) {
                const int rx = static_cast<int>(rx64);
                const int ry = static_cast<int>(ry64);
                if (rectIntersectsFrame(rx, ry, sr->width, sr->height, frameW, frameH)) {
                    outX = rx;
                    outY = ry;
                    outW = sr->width;
                    outH = sr->height;
                    ok = true;
                }
            }
        }
    }

    if (wr) {
        g_free(wr);
    }
    if (sr) {
        g_free(sr);
    }
    return ok;
}

void collectTargetFromNode(AtspiAccessible *node,
                           AtspiRole role,
                           int kind,
                           int priority,
                           int frameScrX,
                           int frameScrY,
                           int frameW,
                           int frameH,
                           bool isX11,
                           bool isQtToolkit,
                           std::vector<TargetRect> &targets)
{
    AtspiComponent *comp = atspi_accessible_get_component_iface(node);
    if (!comp) {
        return;
    }
    int x = 0, y = 0, w = 0, h = 0;
    if (normalizeRectToWindow(comp, frameScrX, frameScrY, frameW, frameH,
                              isX11, isQtToolkit, x, y, w, h)) {
        GError *err = nullptr;

        // Detect multi-line wrapped inline links (e.g. Wikipedia/Reddit prose links) whose
        // union bounding box center can fall on empty non-clickable whitespace between lines.
        int finalKind = kind;
        if (role == ATSPI_ROLE_LINK && h >= 28 && w >= 90) {
            bool wrapped = false;
            if (AtspiText *txt = atspi_accessible_get_text_iface(node)) {
                const gint nchars = atspi_text_get_character_count(txt, &err);
                if (err) {
                    g_clear_error(&err);
                } else if (nchars >= 2) {
                    AtspiRect *rFirst = atspi_text_get_character_extents(txt, 0, ATSPI_COORD_TYPE_WINDOW, &err);
                    if (err) {
                        g_clear_error(&err);
                    }
                    AtspiRect *rLast = atspi_text_get_character_extents(txt, nchars - 1, ATSPI_COORD_TYPE_WINDOW, &err);
                    if (err) {
                        g_clear_error(&err);
                    }
                    if (rFirst && rLast && rFirst->height > 0 && rLast->height > 0) {
                        const int64_t dy = static_cast<int64_t>(rFirst->y) - static_cast<int64_t>(rLast->y);
                        if (std::abs(dy) >= 8) {
                            wrapped = true;
                        }
                    }
                    if (rFirst) {
                        g_free(rFirst);
                    }
                    if (rLast) {
                        g_free(rLast);
                    }
                }
                g_object_unref(txt);
            } else if (h >= 34 && w >= 120) {
                wrapped = true;
            }
            if (wrapped) {
                finalKind = KindWrappedLink;
            }
        }

        gchar *name = atspi_accessible_get_name(node, &err);
        if (err) {
            g_clear_error(&err);
        }
        TargetRect tr;
        tr.x = x;
        tr.y = y;
        tr.w = w;
        tr.h = h;
        tr.kind = finalKind;
        tr.priority = priority;
        tr.role = shortRoleName(role);
        tr.label = sanitizeField(name, 36);
        targets.push_back(std::move(tr));
        g_free(name);
    }
    g_object_unref(comp);
}

void unrefAccessibleArray(GArray *matches)
{
    if (!matches) {
        return;
    }
    for (guint i = 0; i < matches->len; ++i) {
        AtspiAccessible *node = g_array_index(matches, AtspiAccessible *, i);
        if (node) {
            g_object_unref(node);
        }
    }
    g_array_unref(matches);
}

// Fast-path using org.a11y.atspi.Collection.GetMatches (supported natively by Firefox/Gecko,
// Chromium/Electron, WebKitGTK, etc.). Runs the full tree filter inside the app's C++ process
// in ~5-20ms and bypasses CSS wrapper containers that have VISIBLE=true, SHOWING=false.
bool tryCollectionQuery(AtspiAccessible *root,
                        int frameScrX,
                        int frameScrY,
                        int frameW,
                        int frameH,
                        bool isX11,
                        bool isQtToolkit,
                        std::vector<TargetRect> &targets)
{
    if (static_cast<int>(targets.size()) >= kMaxTargets) {
        return false;
    }
    AtspiCollection *col = atspi_accessible_get_collection_iface(root);
    if (!col) {
        return false;
    }

    // Note: AtspiMatchRule stores roles in a 128-bit bitset (gint roles[4]), so only roles < 128
    // are accepted by atspi_match_rule_new without GLib warnings (ATSPI_ROLE_PUSH_BUTTON_MENU=129
    // and ATSPI_ROLE_SWITCH=130 are intentionally omitted here and handled in BFS fallback).
    static const AtspiRole kQueryRoles[] = {
        ATSPI_ROLE_PUSH_BUTTON,
        ATSPI_ROLE_TOGGLE_BUTTON,
        ATSPI_ROLE_CHECK_BOX,
        ATSPI_ROLE_RADIO_BUTTON,
        ATSPI_ROLE_COMBO_BOX,
        ATSPI_ROLE_SPIN_BUTTON,
        ATSPI_ROLE_LINK,
        ATSPI_ROLE_PAGE_TAB,
        ATSPI_ROLE_MENU_ITEM,
        ATSPI_ROLE_CHECK_MENU_ITEM,
        ATSPI_ROLE_RADIO_MENU_ITEM,
        ATSPI_ROLE_ENTRY,
        ATSPI_ROLE_PASSWORD_TEXT,
        ATSPI_ROLE_SLIDER,
        ATSPI_ROLE_LIST_ITEM,
        ATSPI_ROLE_TREE_ITEM,
        ATSPI_ROLE_ICON,
    };

    GArray *rolesArr = g_array_new(FALSE, FALSE, sizeof(AtspiRole));
    for (AtspiRole r : kQueryRoles) {
        if (static_cast<int>(r) < 128) {
            g_array_append_val(rolesArr, r);
        }
    }

    AtspiStateSet *states = atspi_state_set_new(nullptr);
    atspi_state_set_add(states, ATSPI_STATE_SHOWING);
    atspi_state_set_add(states, ATSPI_STATE_SENSITIVE);

    AtspiMatchRule *rule = atspi_match_rule_new(
        states,
        ATSPI_Collection_MATCH_ALL,
        nullptr,
        ATSPI_Collection_MATCH_ALL,
        rolesArr,
        ATSPI_Collection_MATCH_ANY,
        nullptr,
        ATSPI_Collection_MATCH_ALL,
        FALSE);

    const gint remaining = static_cast<gint>(kMaxTargets - targets.size());
    GError *err = nullptr;
    GArray *matches = atspi_collection_get_matches(
        col,
        rule,
        ATSPI_Collection_SORT_ORDER_CANONICAL,
        remaining,
        TRUE,
        &err);

    g_object_unref(rule);
    g_object_unref(states);
    g_array_unref(rolesArr);
    g_object_unref(col);

    if (err) {
        g_clear_error(&err);
        unrefAccessibleArray(matches);
        return false;
    }
    if (!matches || matches->len == 0) {
        unrefAccessibleArray(matches);
        return false;
    }

    const size_t beforeCount = targets.size();
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(kWalkBudgetMs);
    bool budgetExhausted = false;

    for (guint i = 0; i < matches->len; ++i) {
        AtspiAccessible *node = g_array_index(matches, AtspiAccessible *, i);
        if (!node) {
            continue;
        }
        if (!budgetExhausted && static_cast<int>(targets.size()) < kMaxTargets) {
            if ((i & 7) == 0 && std::chrono::steady_clock::now() >= deadline) {
                budgetExhausted = true;
            }
        }
        if (!budgetExhausted && static_cast<int>(targets.size()) < kMaxTargets) {
            GError *rerr = nullptr;
            const AtspiRole role = atspi_accessible_get_role(node, &rerr);
            if (rerr) {
                g_clear_error(&rerr);
            } else {
                int kind = KindButton;
                int priority = 15;
                if (classifyRole(role, nullptr, kind, priority)) {
                    collectTargetFromNode(node, role, kind, priority,
                                          frameScrX, frameScrY, frameW, frameH,
                                          isX11, isQtToolkit, targets);
                }
            }
        }
        g_object_unref(node);
    }

    g_array_unref(matches);
    return targets.size() > beforeCount;
}

void walkTreeBFS(AtspiAccessible *root,
                 int frameScrX,
                 int frameScrY,
                 int frameW,
                 int frameH,
                 bool isX11,
                 bool isQtToolkit,
                 std::vector<TargetRect> &targets)
{
    struct QueueItem {
        AtspiAccessible *node;
        int depth;
    };

    const auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(kWalkBudgetMs);
    std::deque<QueueItem> queue;
    g_object_ref(root);
    queue.push_back({root, 0});

    int nodesVisited = 0;

    while (!queue.empty()) {
        QueueItem cur = queue.front();
        queue.pop_front();

        if (!cur.node) {
            continue;
        }

        if (nodesVisited >= kMaxNodesVisited ||
            static_cast<int>(targets.size()) >= kMaxTargets ||
            ((nodesVisited & 7) == 0 && std::chrono::steady_clock::now() >= deadline)) {
            g_object_unref(cur.node);
            break;
        }
        nodesVisited++;

        AtspiStateSet *states = atspi_accessible_get_state_set(cur.node);
        const bool showing = states ? atspi_state_set_contains(states, ATSPI_STATE_SHOWING) : true;
        const bool visible = states ? atspi_state_set_contains(states, ATSPI_STATE_VISIBLE) : true;
        const bool sensitive = states ? atspi_state_set_contains(states, ATSPI_STATE_SENSITIVE) : true;

        // Prune strictly invisible subtrees, but allow VISIBLE && !SHOWING containers (e.g. CSS
        // fixed/contents wrappers or scroll viewports) whose children ARE showing on screen.
        if (cur.depth > 0 && !visible) {
            if (states) {
                g_object_unref(states);
            }
            g_object_unref(cur.node);
            continue;
        }

        GError *err = nullptr;
        const AtspiRole role = atspi_accessible_get_role(cur.node, &err);
        if (err) {
            g_clear_error(&err);
            if (states) {
                g_object_unref(states);
            }
            g_object_unref(cur.node);
            continue;
        }

        // Skip hidden menus/tabs/offscreen docs cleanly
        if (cur.depth > 0 && !showing &&
            (role == ATSPI_ROLE_MENU_BAR || role == ATSPI_ROLE_POPUP_MENU ||
             role == ATSPI_ROLE_MENU || role == ATSPI_ROLE_DOCUMENT_WEB ||
             role == ATSPI_ROLE_PAGE_TAB_LIST)) {
            if (states) {
                g_object_unref(states);
            }
            g_object_unref(cur.node);
            continue;
        }

        // Embedded web document fast-path if top-level window didn't implement Collection
        if (cur.depth > 0 && showing &&
            (role == ATSPI_ROLE_DOCUMENT_WEB || role == ATSPI_ROLE_DOCUMENT_FRAME)) {
            if (tryCollectionQuery(cur.node, frameScrX, frameScrY, frameW, frameH,
                                   isX11, isQtToolkit, targets)) {
                if (states) {
                    g_object_unref(states);
                }
                g_object_unref(cur.node);
                continue;
            }
        }

        int kind = KindButton;
        int priority = 10;
        bool interactive = showing && sensitive && classifyRole(role, states, kind, priority);

        if (!interactive && showing && sensitive && cur.depth > 0 &&
            (role == ATSPI_ROLE_UNKNOWN || role == ATSPI_ROLE_IMAGE || role == ATSPI_ROLE_CANVAS)) {
            if (AtspiAction *act = atspi_accessible_get_action_iface(cur.node)) {
                const gint nact = atspi_action_get_n_actions(act, &err);
                if (err) {
                    g_clear_error(&err);
                }
                if (nact > 0) {
                    interactive = true;
                    kind = KindButton;
                    priority = 11;
                }
                g_object_unref(act);
            }
        }

        if (interactive && cur.depth > 0) {
            collectTargetFromNode(cur.node, role, kind, priority,
                                  frameScrX, frameScrY, frameW, frameH,
                                  isX11, isQtToolkit, targets);
        }

        if (states) {
            g_object_unref(states);
        }

        const bool shouldDescend = cur.depth < kMaxDepth &&
                                   role != ATSPI_ROLE_ENTRY &&
                                   role != ATSPI_ROLE_PASSWORD_TEXT &&
                                   role != ATSPI_ROLE_SLIDER &&
                                   role != ATSPI_ROLE_LABEL &&
                                   role != ATSPI_ROLE_SCROLL_BAR &&
                                   role != ATSPI_ROLE_SEPARATOR;

        if (shouldDescend) {
            const gint childCount = atspi_accessible_get_child_count(cur.node, &err);
            if (err) {
                g_clear_error(&err);
            } else {
                const gint limit = std::min(childCount, static_cast<gint>(kMaxChildrenPerNode));
                for (gint i = 0; i < limit; ++i) {
                    if ((i & 7) == 0 && std::chrono::steady_clock::now() >= deadline) {
                        break;
                    }
                    AtspiAccessible *child = atspi_accessible_get_child_at_index(cur.node, i, &err);
                    if (err) {
                        g_clear_error(&err);
                        break;
                    }
                    if (child) {
                        queue.push_back({child, cur.depth + 1});
                    }
                }
            }
        }

        g_object_unref(cur.node);
    }

    while (!queue.empty()) {
        if (queue.front().node) {
            g_object_unref(queue.front().node);
        }
        queue.pop_front();
    }
}

void deduplicateTargets(std::vector<TargetRect> &targets)
{
    std::vector<TargetRect> kept;
    kept.reserve(targets.size());
    for (const auto &cand : targets) {
        bool merged = false;
        for (auto &existing : kept) {
            if (std::abs(existing.x - cand.x) <= 4 &&
                std::abs(existing.y - cand.y) <= 4 &&
                std::abs(existing.w - cand.w) <= 6 &&
                std::abs(existing.h - cand.h) <= 6) {
                if (cand.priority > existing.priority ||
                    (cand.priority == existing.priority && existing.label == "-" && cand.label != "-")) {
                    existing = cand;
                }
                merged = true;
                break;
            }
        }
        if (!merged) {
            kept.push_back(cand);
        }
    }
    targets.swap(kept);
}

int scoreWindowCandidate(AtspiAccessible *win, const QueryRequest &req,
                         int &outScrX, int &outScrY, int &outW, int &outH)
{
    GError *err = nullptr;
    const AtspiRole role = atspi_accessible_get_role(win, &err);
    if (err) {
        g_clear_error(&err);
        return -100000;
    }
    if (!isTopLevelWindowRole(role)) {
        return -100000;
    }

    AtspiStateSet *states = atspi_accessible_get_state_set(win);
    const bool showing = states ? atspi_state_set_contains(states, ATSPI_STATE_SHOWING) : false;
    const bool active = states ? atspi_state_set_contains(states, ATSPI_STATE_ACTIVE) : false;
    if (states) {
        g_object_unref(states);
    }

    AtspiComponent *comp = atspi_accessible_get_component_iface(win);
    if (!comp) {
        return -100000;
    }
    AtspiRect *sr = atspi_component_get_extents(comp, ATSPI_COORD_TYPE_SCREEN, &err);
    if (err) {
        g_clear_error(&err);
    }
    g_object_unref(comp);
    if (!sr || sr->width <= 0 || sr->height <= 0) {
        if (sr) {
            g_free(sr);
        }
        return -100000;
    }

    outScrX = sr->x;
    outScrY = sr->y;
    outW = sr->width;
    outH = sr->height;
    g_free(sr);

    if (!showing) {
        return -100000;
    }

    int score = 500;
    if (active) {
        score += 120;
    }
    if (role == ATSPI_ROLE_FRAME || role == ATSPI_ROLE_DIALOG) {
        score += 80;
    }

    if (req.width > 0 && req.height > 0) {
        const int64_t dw = std::abs(static_cast<int64_t>(outW) - static_cast<int64_t>(req.width));
        const int64_t dh = std::abs(static_cast<int64_t>(outH) - static_cast<int64_t>(req.height));
        if (dw <= 4 && dh <= 4) {
            score += 400;
        } else if (dw <= 48 && dh <= 60) {
            score += static_cast<int>(200 - (dw + dh));
        } else {
            score -= static_cast<int>(std::min<int64_t>(800, dw + dh));
        }
    }

    gchar *name = atspi_accessible_get_name(win, &err);
    if (err) {
        g_clear_error(&err);
    }
    if (name && *name && !req.caption.empty()) {
        std::string wname(name);
        if (wname == req.caption) {
            score += 500;
        } else if (wname.find(req.caption) != std::string::npos ||
                   req.caption.find(wname) != std::string::npos) {
            score += 250;
        }
    }
    g_free(name);

    return score;
}

bool isQtAppToolkit(AtspiAccessible *app)
{
    if (!app) {
        return false;
    }
    GError *err = nullptr;
    gchar *tk = atspi_accessible_get_toolkit_name(app, &err);
    if (err) {
        g_clear_error(&err);
    }
    bool isQt = false;
    if (tk) {
        std::string lower(tk);
        for (char &ch : lower) {
            ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
        }
        isQt = (lower.find("qt") != std::string::npos);
        g_free(tk);
    }
    return isQt;
}

IndexResult indexWindowForQuery(const QueryRequest &req)
{
    IndexResult res;
    res.seq = req.seq;
    res.pid = req.pid;
    res.frameW = req.width;
    res.frameH = req.height;
    res.coordMode = 0;

    if (req.pid == 0) {
        return res;
    }

    AtspiAccessible *desktop = atspi_get_desktop(0);
    if (!desktop) {
        return res;
    }

    GError *err = nullptr;
    const gint appCount = atspi_accessible_get_child_count(desktop, &err);
    if (err) {
        g_clear_error(&err);
        g_object_unref(desktop);
        return res;
    }

    AtspiAccessible *matchedApp = nullptr;
    for (gint i = 0; i < appCount; ++i) {
        AtspiAccessible *app = atspi_accessible_get_child_at_index(desktop, i, &err);
        if (err) {
            g_clear_error(&err);
            continue;
        }
        if (!app) {
            continue;
        }
        const guint pid = atspi_accessible_get_process_id(app, &err);
        if (err) {
            g_clear_error(&err);
            g_object_unref(app);
            continue;
        }
        if (pid == req.pid) {
            matchedApp = app;
            break;
        }
        g_object_unref(app);
    }
    g_object_unref(desktop);

    if (!matchedApp) {
        return res;
    }

    const bool isQtToolkit = isQtAppToolkit(matchedApp);
    const gint winCount = atspi_accessible_get_child_count(matchedApp, &err);
    if (err) {
        g_clear_error(&err);
        g_object_unref(matchedApp);
        return res;
    }

    AtspiAccessible *bestWin = nullptr;
    int bestScore = 100; // Minimum quality threshold: reject hidden / mismatched background windows
    int bestScrX = 0, bestScrY = 0, bestW = 0, bestH = 0;

    for (gint j = 0; j < std::min(winCount, static_cast<gint>(kMaxTopWindows)); ++j) {
        AtspiAccessible *w = atspi_accessible_get_child_at_index(matchedApp, j, &err);
        if (err) {
            g_clear_error(&err);
            continue;
        }
        if (!w) {
            continue;
        }
        int sx = 0, sy = 0, sw = 0, sh = 0;
        const int sc = scoreWindowCandidate(w, req, sx, sy, sw, sh);
        if (sc > bestScore) {
            if (bestWin) {
                g_object_unref(bestWin);
            }
            bestWin = w;
            bestScore = sc;
            bestScrX = sx;
            bestScrY = sy;
            bestW = sw;
            bestH = sh;
        } else {
            g_object_unref(w);
        }
    }
    g_object_unref(matchedApp);

    if (!bestWin) {
        return res;
    }

    std::vector<TargetRect> targets;
    targets.reserve(96);

    // 1) Try native server-side Collection.GetMatches first (~7ms for all of Firefox + DOM!)
    if (!tryCollectionQuery(bestWin, bestScrX, bestScrY, bestW, bestH, req.isX11, isQtToolkit, targets)) {
        // 2) Fallback to BFS walk for toolkits without server-side Collection (Qt6/Plasma/GTK4)
        walkTreeBFS(bestWin, bestScrX, bestScrY, bestW, bestH, req.isX11, isQtToolkit, targets);
    }
    g_object_unref(bestWin);

    deduplicateTargets(targets);
    res.frameW = bestW;
    res.frameH = bestH;
    res.targets = std::move(targets);
    return res;
}

bool getSessionAccessibilityEnabled(bool &outEnabled)
{
    GError *err = nullptr;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &err);
    if (!bus) {
        if (err) {
            g_clear_error(&err);
        }
        return false;
    }
    GVariant *reply = g_dbus_connection_call_sync(
        bus,
        "org.a11y.Bus",
        "/org/a11y/bus",
        "org.freedesktop.DBus.Properties",
        "Get",
        g_variant_new("(ss)", "org.a11y.Status", "IsEnabled"),
        G_VARIANT_TYPE("(v)"),
        G_DBUS_CALL_FLAGS_NONE,
        1000,
        nullptr,
        &err);
    bool ok = false;
    if (reply) {
        GVariant *inner = nullptr;
        g_variant_get(reply, "(v)", &inner);
        if (inner) {
            if (g_variant_is_of_type(inner, G_VARIANT_TYPE_BOOLEAN)) {
                outEnabled = g_variant_get_boolean(inner);
                ok = true;
            }
            g_variant_unref(inner);
        }
        g_variant_unref(reply);
    }
    if (err) {
        g_clear_error(&err);
    }
    g_object_unref(bus);
    return ok;
}

bool setSessionAccessibilityEnabled(bool enabled)
{
    GError *err = nullptr;
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &err);
    if (!bus) {
        if (err) {
            g_clear_error(&err);
        }
        return false;
    }
    GVariant *val = g_variant_new("(ssv)", "org.a11y.Status", "IsEnabled", g_variant_new_boolean(enabled));
    GVariant *reply = g_dbus_connection_call_sync(
        bus,
        "org.a11y.Bus",
        "/org/a11y/bus",
        "org.freedesktop.DBus.Properties",
        "Set",
        val,
        nullptr,
        G_DBUS_CALL_FLAGS_NONE,
        1000,
        nullptr,
        &err);
    bool ok = (reply != nullptr && err == nullptr);
    if (reply) {
        g_variant_unref(reply);
    }
    if (err) {
        g_clear_error(&err);
    }
    g_object_unref(bus);
    return ok;
}

bool validateRuntimeDir(const char *runtimeDir)
{
    if (!runtimeDir || !*runtimeDir) {
        return false;
    }
    struct stat st{};
    if (::lstat(runtimeDir, &st) != 0) {
        return false;
    }
    if (!S_ISDIR(st.st_mode)) {
        return false;
    }
    if (st.st_uid != ::getuid()) {
        return false;
    }
    if ((st.st_mode & 0777) != 0700) {
        return false;
    }
    return true;
}

std::string serializeResult(const IndexResult &res)
{
    std::ostringstream oss;
    oss << "T " << res.seq << ' ' << res.pid << ' ' << res.frameW << ' ' << res.frameH
        << ' ' << res.coordMode << ' ' << res.targets.size() << '\n';
    for (const auto &t : res.targets) {
        oss << "R " << t.x << ' ' << t.y << ' ' << t.w << ' ' << t.h << ' '
            << t.kind << ' ' << t.priority << ' ' << t.role << ' ' << t.label << '\n';
    }
    oss << "END\n";
    return oss.str();
}

class IndexerDaemon
{
public:
    explicit IndexerDaemon(std::string sockPath)
        : m_sockPath(std::move(sockPath))
    {
    }

    ~IndexerDaemon()
    {
        deactivateSession();
        disconnectSocket();
        if (m_reconnectSourceId) {
            g_source_remove(m_reconnectSourceId);
            m_reconnectSourceId = 0;
        }
        if (m_listener) {
            g_object_unref(m_listener);
            m_listener = nullptr;
        }
    }

    bool start()
    {
        // Stay completely idle (no global AT-SPI2 enablement, no event listeners)
        // until KWin connects and explicitly requests activation via "E 1".
        atspi_set_timeout(150, 250);
        m_listener = atspi_event_listener_new(&IndexerDaemon::onAtspiEvent, this, nullptr);

        tryConnect();
        m_reconnectSourceId = g_timeout_add(1500, &IndexerDaemon::onReconnectTimer, this);
        return true;
    }

private:
    static constexpr const char *kAtspiEvents[] = {
        "object:children-changed",
        "object:state-changed:showing",
        "object:bounds-changed",
        "window:activate",
    };

    void activateSession()
    {
        if (m_enabled) {
            return;
        }
        m_enabled = true;

        bool wasEnabled = false;
        if (getSessionAccessibilityEnabled(wasEnabled)) {
            if (!wasEnabled) {
                if (setSessionAccessibilityEnabled(true)) {
                    m_weEnabledA11y = true;
                }
            }
        } else {
            if (setSessionAccessibilityEnabled(true)) {
                m_weEnabledA11y = true;
            }
        }

        if (m_listener && !m_listenersRegistered) {
            GError *err = nullptr;
            for (const char *ev : kAtspiEvents) {
                atspi_event_listener_register(m_listener, ev, &err);
                if (err) {
                    g_clear_error(&err);
                }
            }
            m_listenersRegistered = true;
        }
    }

    void deactivateSession()
    {
        m_enabled = false;
        m_current = QueryRequest{};
        if (m_debounceSourceId) {
            g_source_remove(m_debounceSourceId);
            m_debounceSourceId = 0;
        }
        if (m_listener && m_listenersRegistered) {
            for (const char *ev : kAtspiEvents) {
                atspi_event_listener_deregister(m_listener, ev, nullptr);
            }
            m_listenersRegistered = false;
        }
        if (m_weEnabledA11y) {
            setSessionAccessibilityEnabled(false);
            m_weEnabledA11y = false;
        }
    }

    static void onAtspiEvent(AtspiEvent *event, void *userData)
    {
        auto *self = static_cast<IndexerDaemon *>(userData);
        // Fast short-circuit before making any synchronous AT-SPI2 D-Bus round-trips
        if (!self || !event || !event->source || !self->m_enabled || self->m_fd < 0 ||
            self->m_debounceSourceId != 0 || self->m_current.pid == 0) {
            if (event) {
                g_boxed_free(ATSPI_TYPE_EVENT, event);
            }
            return;
        }

        GError *err = nullptr;
        AtspiAccessible *app = atspi_accessible_get_application(event->source, &err);
        if (err) {
            g_clear_error(&err);
        }
        bool relevant = false;
        if (app) {
            const guint pid = atspi_accessible_get_process_id(app, &err);
            if (err) {
                g_clear_error(&err);
            } else if (pid == self->m_current.pid) {
                relevant = true;
            }
            g_object_unref(app);
        }
        g_boxed_free(ATSPI_TYPE_EVENT, event);

        if (relevant) {
            self->scheduleReindex();
        }
    }

    static gboolean onReconnectTimer(gpointer userData)
    {
        auto *self = static_cast<IndexerDaemon *>(userData);
        if (self->m_fd < 0) {
            self->tryConnect();
        }
        return G_SOURCE_CONTINUE;
    }

    static gboolean onDebounceTimer(gpointer userData)
    {
        auto *self = static_cast<IndexerDaemon *>(userData);
        self->m_debounceSourceId = 0;
        self->runIndexAndSend();
        return G_SOURCE_REMOVE;
    }

    static gboolean onSocketReadable(GIOChannel * /*ch*/, GIOCondition cond, gpointer userData)
    {
        auto *self = static_cast<IndexerDaemon *>(userData);
        if (cond & G_IO_IN) {
            char buf[2048];
            ssize_t n = 0;
            do {
                n = ::read(self->m_fd, buf, sizeof(buf));
            } while (n < 0 && errno == EINTR);

            if (n <= 0) {
                self->disconnectSocket();
                return G_SOURCE_REMOVE;
            }
            if (self->m_rxBuf.size() + static_cast<size_t>(n) > kMaxRxBufBytes) {
                std::fprintf(stderr, "thorch-a11y-indexer: rx buffer overflow, disconnecting\n");
                self->disconnectSocket();
                return G_SOURCE_REMOVE;
            }
            self->m_rxBuf.append(buf, static_cast<size_t>(n));

            // Coalesce all queued lines first so rapid window sweeps run only the newest query
            bool pendingQuery = false;
            size_t nl = 0;
            while ((nl = self->m_rxBuf.find('\n')) != std::string::npos) {
                std::string line = self->m_rxBuf.substr(0, nl);
                self->m_rxBuf.erase(0, nl + 1);
                if (self->parseLine(line)) {
                    pendingQuery = true;
                }
            }
            if (pendingQuery && self->m_enabled && self->m_fd >= 0) {
                self->runIndexAndSend();
            }
        }
        if (cond & (G_IO_HUP | G_IO_ERR | G_IO_NVAL)) {
            self->disconnectSocket();
            return G_SOURCE_REMOVE;
        }
        return G_SOURCE_CONTINUE;
    }

    void tryConnect()
    {
        if (m_fd >= 0) {
            return;
        }
        const int fd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
        if (fd < 0) {
            return;
        }
        sockaddr_un addr{};
        addr.sun_family = AF_UNIX;
        if (m_sockPath.size() >= sizeof(addr.sun_path)) {
            ::close(fd);
            return;
        }
        std::strncpy(addr.sun_path, m_sockPath.c_str(), sizeof(addr.sun_path) - 1);
        if (::connect(fd, reinterpret_cast<sockaddr *>(&addr), sizeof(addr)) != 0) {
            ::close(fd);
            return;
        }

        // Verify the socket server belongs to our exact UID
        ucred cred{};
        socklen_t credLen = sizeof(cred);
        if (::getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &cred, &credLen) != 0 || cred.uid != ::getuid()) {
            std::fprintf(stderr, "thorch-a11y-indexer: peer UID verification failed, rejecting socket\n");
            ::close(fd);
            return;
        }

        // Bound outbound writes so a stalled compositor can never deadlock the indexer
        timeval sndTimeout{};
        sndTimeout.tv_sec = 0;
        sndTimeout.tv_usec = 250000;
        ::setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &sndTimeout, sizeof(sndTimeout));

        m_fd = fd;
        m_rxBuf.clear();
        m_channel = g_io_channel_unix_new(m_fd);
        g_io_channel_set_encoding(m_channel, nullptr, nullptr);
        g_io_channel_set_buffered(m_channel, FALSE);
        m_ioWatchId = g_io_add_watch(
            m_channel,
            static_cast<GIOCondition>(G_IO_IN | G_IO_HUP | G_IO_ERR | G_IO_NVAL),
            &IndexerDaemon::onSocketReadable,
            this);
        std::fprintf(stderr, "thorch-a11y-indexer: connected to %s\n", m_sockPath.c_str());
    }

    void disconnectSocket()
    {
        if (m_ioWatchId) {
            g_source_remove(m_ioWatchId);
            m_ioWatchId = 0;
        }
        if (m_channel) {
            g_io_channel_unref(m_channel);
            m_channel = nullptr;
        }
        if (m_fd >= 0) {
            ::close(m_fd);
            m_fd = -1;
        }
        m_rxBuf.clear();
        // Always release global AT-SPI2 listeners and IsEnabled when disconnected from KWin
        deactivateSession();
    }

    bool parseLine(const std::string &line)
    {
        if (line.empty()) {
            return false;
        }
        if (line[0] == 'E' && line.size() >= 3) {
            if (line[2] == '1') {
                activateSession();
            } else {
                deactivateSession();
            }
            return false;
        }
        if (line[0] == 'Q') {
            std::istringstream iss(line.substr(1));
            QueryRequest req;
            int x11 = 0;
            if (!(iss >> req.seq >> req.pid >> req.width >> req.height >> x11)) {
                return false;
            }
            req.isX11 = (x11 != 0);
            std::string rest;
            std::getline(iss, rest);
            if (!rest.empty() && rest[0] == ' ') {
                rest.erase(0, 1);
            }
            req.caption = rest;
            m_current = req;
            if (m_debounceSourceId) {
                g_source_remove(m_debounceSourceId);
                m_debounceSourceId = 0;
            }
            return true;
        }
        return false;
    }

    void scheduleReindex()
    {
        if (m_debounceSourceId || !m_enabled || m_fd < 0) {
            return;
        }
        const auto sinceLast = std::chrono::duration_cast<std::chrono::milliseconds>(
                                   std::chrono::steady_clock::now() - m_lastWalkEnd)
                                   .count();
        const guint delayMs = static_cast<guint>(
            std::max<int64_t>(kDebounceMs, kMinReindexGapMs - sinceLast));
        m_debounceSourceId = g_timeout_add(delayMs, &IndexerDaemon::onDebounceTimer, this);
    }

    void runIndexAndSend()
    {
        if (m_fd < 0 || !m_enabled || m_current.pid == 0) {
            return;
        }
        const IndexResult res = indexWindowForQuery(m_current);
        m_lastWalkEnd = std::chrono::steady_clock::now();
        const std::string wire = serializeResult(res);
        const char *ptr = wire.data();
        size_t rem = wire.size();
        while (rem > 0) {
            const ssize_t w = ::send(m_fd, ptr, rem, MSG_NOSIGNAL);
            if (w < 0) {
                if (errno == EINTR) {
                    continue;
                }
                disconnectSocket();
                break;
            }
            if (w == 0) {
                disconnectSocket();
                break;
            }
            ptr += w;
            rem -= static_cast<size_t>(w);
        }
    }

    std::string m_sockPath;
    int m_fd = -1;
    GIOChannel *m_channel = nullptr;
    guint m_ioWatchId = 0;
    guint m_reconnectSourceId = 0;
    guint m_debounceSourceId = 0;
    AtspiEventListener *m_listener = nullptr;
    bool m_listenersRegistered = false;
    bool m_weEnabledA11y = false;
    std::string m_rxBuf;
    QueryRequest m_current;
    bool m_enabled = false;
    std::chrono::steady_clock::time_point m_lastWalkEnd{};
};

gboolean onUnixSignal(gpointer userData)
{
    auto *loop = static_cast<GMainLoop *>(userData);
    g_main_loop_quit(loop);
    return G_SOURCE_REMOVE;
}

} // namespace

int main(int argc, char **argv)
{
    ::signal(SIGPIPE, SIG_IGN);

    const int initStatus = atspi_init();
    if (initStatus != 0 && initStatus != 1) {
        std::fprintf(stderr, "thorch-a11y-indexer: atspi_init failed (%d)\n", initStatus);
        return 1;
    }

    if (argc >= 3 && std::strcmp(argv[1], "--oneshot") == 0) {
        bool wasEnabled = false;
        const bool hadState = getSessionAccessibilityEnabled(wasEnabled);
        if (!hadState || !wasEnabled) {
            setSessionAccessibilityEnabled(true);
        }
        atspi_set_timeout(150, 250);
        QueryRequest req;
        req.seq = 1;
        req.pid = static_cast<uint32_t>(std::strtoul(argv[2], nullptr, 10));
        if (argc >= 5) {
            req.width = std::atoi(argv[3]);
            req.height = std::atoi(argv[4]);
        }
        if (argc >= 6) {
            req.caption = argv[5];
        }
        const auto t0 = std::chrono::steady_clock::now();
        const IndexResult res = indexWindowForQuery(req);
        const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                            std::chrono::steady_clock::now() - t0)
                            .count();
        std::fprintf(stderr, "indexed pid=%u frame=%dx%d targets=%zu in %lldms\n",
                     res.pid, res.frameW, res.frameH, res.targets.size(), static_cast<long long>(ms));
        const std::string wire = serializeResult(res);
        std::fwrite(wire.data(), 1, wire.size(), stdout);
        if (hadState && !wasEnabled) {
            setSessionAccessibilityEnabled(false);
        }
        atspi_exit();
        return 0;
    }

    const char *runtimeDir = std::getenv("XDG_RUNTIME_DIR");
    if (!validateRuntimeDir(runtimeDir)) {
        std::fprintf(stderr, "thorch-a11y-indexer: invalid or insecure XDG_RUNTIME_DIR\n");
        atspi_exit();
        return 1;
    }
    std::string sockPath = std::string(runtimeDir) + "/thorch-magnetic-mouse.sock";
    if (argc >= 3 && std::strcmp(argv[1], "--socket") == 0) {
        sockPath = argv[2];
    }

    GMainLoop *loop = g_main_loop_new(nullptr, FALSE);
    g_unix_signal_add(SIGINT, onUnixSignal, loop);
    g_unix_signal_add(SIGTERM, onUnixSignal, loop);

    {
        IndexerDaemon daemon(sockPath);
        daemon.start();
        g_main_loop_run(loop);
    }

    g_main_loop_unref(loop);
    atspi_exit();
    return 0;
}

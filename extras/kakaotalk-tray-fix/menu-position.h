/* Pure geometry shared by the Wine helper and its offline regression check. */
#ifndef KAKAOTALK_MENU_POSITION_H
#define KAKAOTALK_MENU_POSITION_H

struct tray_rect { int left, top, right, bottom; };
struct tray_point { int x, y; };

static int tray_scale(int value, int span, int logical_span)
{
    long long product = (long long)value * span;
    return (int)((product + (product < 0 ? -logical_span / 2 : logical_span / 2))
                 / logical_span);
}

static int tray_clamp(int value, int lower, int upper)
{
    if (upper < lower) return lower;
    return value < lower ? lower : value > upper ? upper : value;
}

static int tray_menu_position(int logical_width, int logical_height,
                             struct tray_rect logical_work, struct tray_rect wine_screen,
                             struct tray_point anchor, int width, int height,
                             struct tray_rect *work, struct tray_point *position)
{
    int screen_width = wine_screen.right - wine_screen.left;
    int screen_height = wine_screen.bottom - wine_screen.top;
    if (logical_width <= 0 || logical_height <= 0 || screen_width <= 0 || screen_height <= 0
        || logical_work.left < 0 || logical_work.top < 0
        || logical_work.right > logical_width || logical_work.bottom > logical_height
        || logical_work.right <= logical_work.left || logical_work.bottom <= logical_work.top
        || width <= 0 || height <= 0) return 0;
    /* Reject incompatible/stale coordinate spaces rather than teleporting a menu. */
    if (anchor.x < wine_screen.left || anchor.x >= wine_screen.right
        || anchor.y < wine_screen.top || anchor.y >= wine_screen.bottom) return 0;
    work->left = wine_screen.left + tray_scale(logical_work.left, screen_width, logical_width);
    work->top = wine_screen.top + tray_scale(logical_work.top, screen_height, logical_height);
    work->right = wine_screen.left + tray_scale(logical_work.right, screen_width, logical_width);
    work->bottom = wine_screen.top + tray_scale(logical_work.bottom, screen_height, logical_height);
    if (work->right - work->left < width + 8 || work->bottom - work->top < height + 8) return 0;
    int x = anchor.x, y = anchor.y - height - 8;
    if (anchor.y >= work->bottom) y = work->bottom - height - 4;
    else if (anchor.y <= work->top) y = work->top + 4;
    else if (anchor.x <= work->left) { x = work->left + 4; y = anchor.y; }
    else if (anchor.x >= work->right) { x = work->right - width - 4; y = anchor.y; }
    position->x = tray_clamp(x, work->left + 4, work->right - width - 4);
    position->y = tray_clamp(y, work->top + 4, work->bottom - height - 4);
    return 1;
}

static int tray_menu_position_logical_anchor(int logical_width, int logical_height,
                                             struct tray_rect logical_work,
                                             struct tray_rect wine_screen,
                                             struct tray_point logical_anchor,
                                             int width, int height,
                                             struct tray_rect *work,
                                             struct tray_point *position)
{
    int screen_width = wine_screen.right - wine_screen.left;
    int screen_height = wine_screen.bottom - wine_screen.top;
    if (logical_width <= 0 || logical_height <= 0 || screen_width <= 0 || screen_height <= 0
        || logical_anchor.x < 0 || logical_anchor.x >= logical_width
        || logical_anchor.y < 0 || logical_anchor.y >= logical_height) return 0;
    struct tray_point physical_anchor = {
        wine_screen.left + tray_scale(logical_anchor.x, screen_width, logical_width),
        wine_screen.top + tray_scale(logical_anchor.y, screen_height, logical_height),
    };
    return tray_menu_position(logical_width, logical_height, logical_work, wine_screen,
                              physical_anchor, width, height, work, position);
}

/* The running v1 service passes an already-scaled work area, but its
   xdpyinfo connection may use a different uniform scale from Wine. On the
   current single display with a bottom panel, the work area spans the whole
   display width. Recover that scale from Wine's own width. This preserves
   the old CLI while the new service passes raw desktop geometry directly. */
static int tray_legacy_menu_position(struct tray_rect reported_work,
                                    struct tray_rect wine_screen,
                                    struct tray_point anchor, int width, int height,
                                    struct tray_rect *work, struct tray_point *position)
{
    int screen_width = wine_screen.right - wine_screen.left;
    int screen_height = wine_screen.bottom - wine_screen.top;
    if (wine_screen.left || wine_screen.top || reported_work.left || reported_work.top
        || screen_width <= 0 || screen_height <= 0 || reported_work.right <= 0) return 0;
    int logical_height = tray_scale(screen_height, reported_work.right, screen_width);
    return tray_menu_position(reported_work.right, logical_height, reported_work,
                              wine_screen, anchor, width, height, work, position);
}
#endif

#include <assert.h>
#include <stdio.h>
#include "menu-position.h"

int main(void)
{
    struct tray_rect logical = {0, 0, 1707, 1021};
    struct tray_rect wine = {0, 0, 2560, 1600}, work;
    struct tray_point anchor = {1935, 1568}, position;
    /* Recorded 150% desktop: menu ends four pixels above the panel. */
    assert(tray_menu_position(1707, 1067, logical, wine, anchor, 124, 151, &work, &position));
    assert(work.right == 2560 && work.bottom == 1531);
    assert(position.x == 1935 && position.y == 1376);
    /* Both actual v1 log records must produce exactly the same placement. */
    assert(tray_legacy_menu_position((struct tray_rect){0, 0, 1706, 1020}, wine,
                                    anchor, 124, 151, &work, &position));
    assert(work.right == 2560 && work.bottom == 1531);
    assert(position.x == 1935 && position.y == 1376);
    assert(tray_legacy_menu_position((struct tray_rect){0, 0, 2560, 1531}, wine,
                                    anchor, 124, 151, &work, &position));
    assert(position.x == 1935 && position.y == 1376);
    /* A smaller logical desktop maps into the SAME Wine coordinate system. */
    logical = (struct tray_rect){0, 0, 1280, 765};
    assert(tray_menu_position(1280, 800, logical, wine, anchor, 124, 151, &work, &position));
    assert(work.right == 2560 && work.bottom == 1530 && position.y == 1375);
    /* Refuse the actual regression's incompatible 1706x1066 screen view. */
    wine = (struct tray_rect){0, 0, 1706, 1066};
    assert(!tray_menu_position(1280, 800, logical, wine, anchor, 124, 151, &work, &position));
    /* Reject missing geometry without division or arbitrary menu placement. */
    assert(!tray_menu_position(0, 800, logical, wine, anchor, 124, 151, &work, &position));
    assert(!tray_legacy_menu_position((struct tray_rect){40, 0, 1706, 1020}, wine,
                                     anchor, 124, 151, &work, &position));
    /* Hyprland/Waybar sends logical anchor coordinates even with force_zero_scaling. */
    wine = (struct tray_rect){0, 0, 2560, 1600};
    logical = (struct tray_rect){0, 51, 1600, 1000};
    assert(tray_menu_position_logical_anchor(1600, 1000, logical, wine,
                                             (struct tray_point){1354, 29},
                                             188, 220, &work, &position));
    assert(work.top == 82 && position.x == 2166 && position.y == 86);
    /* Reject out-of-range logical anchor coordinates. */
    assert(!tray_menu_position_logical_anchor(1600, 1000, logical, wine,
                                              (struct tray_point){1600, 29},
                                              188, 220, &work, &position));
    puts("Recorded positioning regression and geometry validation passed.");
    return 0;
}

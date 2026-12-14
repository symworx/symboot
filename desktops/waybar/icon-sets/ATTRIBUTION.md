# Waybar icon sets

These drawings are used by the bar. They are not part of the Apache-2.0
code. Each set is a directory the dot menu can copy onto the bar.

The menu row is Icons. The choice is stored in ~/.config/desktop/icon-set.
minimalistic is the default. The other choice is line.

## minimalistic

Solar Linear Icons by Solar Icons.
License: Creative Commons Attribution 4.0.
https://creativecommons.org/licenses/by/4.0/

Source page for the full battery, matched to the downloaded file:
https://www.svgrepo.com/svg/524285/battery-full-minimalistic/
Author page: https://www.figma.com/community/file/1166831539721848736

The low, half, and charge files use the same Solar battery body.
battery-critical.svg is the same drawing as battery-low.svg.

## line

Line Color battery icons. The 10% file matches the public-domain drawing
by Mary Akveo:
https://www.svgviewer.dev/s/500334/battery-10

The other files in this directory are the same Line Color pack from the
same download (same ids, colors, and generator).

The bar uses five names. The rest are here to be sourced later.

- battery-critical.svg comes from battery-10
- battery-low.svg comes from battery-30
- battery-half.svg comes from battery-50
- battery-full.svg comes from battery-100
- battery-charge.svg comes from battery-charge-alert (the bolt plus the alert mark)

## Change

Every file here is marked icon-fg. bar-tools chrome paints the stroke
to the bar text color. Shipped color is the Ristretto cream #e6d9db.
The shapes are otherwise the downloaded paths.

Aggregates (7 tiers x 7 scenarios x 7 rotations = 343 runs per configuration; non-wall = shot0, shot10, up400, up1150, hit = 245 runs):

| Config | Recovered all / non-wall | abs(bias to centroid), non-wall: median / 95th pct / max | Anchors 3 / 4 / other | Early swing median / max (non-wall, no angled shot) | Settle median / max (same) | Angled shot (shot10) swing median / max, settle median / max | Penetration max | Pins held, finite, attached |
|---|---|---|---|---|---|---|---|---|
| parity | 292/343 · 245/245 | 2.89 / 7.64 / 10.53 px | 150 / 95 / 0 | 4.5 / 17.9 px | 8.1 / 13.0 s | 13.7 / 34.1 px, 12.4 / 14.7 s | -0.0000 | True, True, True |
| balanced | 279/343 · 230/245 | 0.38 / 3.61 / 4.34 px | 134 / 111 / 0 | 1.7 / 7.3 px | 6.9 / 10.6 s | 13.7 / 28.6 px, 11.9 / 14.1 s | -0.0000 | True, True, True |

Per tier (non-wall, straight impacts and hit: shot0, up400, up1150, hit; 7 rotations each = 28 runs):

| Tier | Config | abs(bias) median / max px | Anchors 3/4 | Early swing median / max px | Settle median / max s | Recovered | h/w 20 s min | Max stretch 20 s |
|---|---|---|---|---|---|---|---|---|
| 0 | parity | 2.69 / 4.98 | 28/0 | 3.9 / 7.1 | 6.7 / 8.4 | 28/28 | 0.997 | 1.060 |
| 0 | balanced | 0.00 / 2.63 | 13/15 | 0.1 / 4.0 | 3.0 / 7.4 | 16/28 | 0.873 | 1.116 |
| 1 | parity | 2.60 / 9.44 | 5/23 | 4.0 / 9.3 | 6.8 / 9.5 | 28/28 | 0.950 | 1.081 |
| 1 | balanced | 1.09 / 2.89 | 15/13 | 2.4 / 4.6 | 5.7 / 9.5 | 28/28 | 0.956 | 1.061 |
| 2 | parity | 2.90 / 6.13 | 28/0 | 5.3 / 12.8 | 7.9 / 11.1 | 28/28 | 1.022 | 1.060 |
| 2 | balanced | 0.21 / 2.98 | 14/14 | 0.9 / 6.5 | 6.7 / 9.3 | 28/28 | 0.995 | 1.060 |
| 3 | parity | 3.29 / 10.53 | 3/25 | 4.5 / 17.9 | 8.8 / 11.4 | 28/28 | 0.999 | 1.066 |
| 3 | balanced | 0.81 / 3.27 | 19/9 | 3.5 / 6.4 | 7.8 / 10.6 | 28/28 | 1.001 | 1.042 |
| 4 | parity | 3.54 / 7.27 | 28/0 | 5.7 / 11.9 | 9.4 / 13.0 | 28/28 | 1.032 | 1.040 |
| 4 | balanced | 1.27 / 3.57 | 15/13 | 1.6 / 6.4 | 7.7 / 9.6 | 28/28 | 1.007 | 1.040 |
| 5 | parity | 3.16 / 7.64 | 2/26 | 5.6 / 13.2 | 9.2 / 11.3 | 28/28 | 1.003 | 1.040 |
| 5 | balanced | 1.56 / 3.92 | 9/19 | 3.6 / 7.3 | 8.4 / 10.1 | 28/28 | 1.003 | 1.038 |
| 6 | parity | 0.00 / 8.76 | 28/0 | 0.8 / 14.6 | 7.3 / 12.3 | 28/28 | 1.021 | 1.030 |
| 6 | balanced | 0.00 / 4.34 | 23/5 | 0.8 / 5.9 | 7.3 / 10.1 | 28/28 | 1.006 | 1.032 |

By rotation (non-wall straight impacts and hit, all tiers; 28 runs per cell): abs(bias) median / max px, early swing median px

| Rotation | parity | balanced |
|---|---|---|
| 0 | 0.00 / 1.61, swing 0.1 | 0.00 / 1.61, swing 0.1 |
| 15 | 3.26 / 8.28, swing 5.0 | 1.48 / 3.27, swing 2.7 |
| 30 | 2.38 / 6.47, swing 4.2 | 1.60 / 3.61, swing 2.7 |
| 45 | 3.29 / 10.53, swing 4.7 | 0.79 / 3.92, swing 1.9 |
| 90 | 0.00 / 7.64, swing 0.2 | 0.00 / 1.08, swing 0.1 |
| quarter | 3.20 / 10.53, swing 5.3 | 2.94 / 4.34, swing 4.9 |
| half | 5.77 / 8.76, swing 9.0 | 0.03 / 1.63, swing 0.1 |

Walls (nearwall, corner; 49 runs each per configuration):

| Config | Scenario | Recovered | Wall pins median / max | Ceiling pins min-max | h/w 20 s range | Max stretch 20 s |
|---|---|---|---|---|---|---|
| parity | nearwall | 41/49 | 0 / 5 | 3-4 | 0.853-1.089 | 1.113 |
| parity | corner | 6/49 | 4 / 6 | 1-4 | 1.062-1.865 | 1.309 |
| balanced | nearwall | 40/49 | 0 / 5 | 3-4 | 0.811-1.089 | 1.113 |
| balanced | corner | 9/49 | 4 / 6 | 1-4 | 1.062-1.865 | 1.309 |

Hit from below (49 runs per configuration):
- parity: pins added after the hit: max 0; h/w min after the hit 0.522; settle after the hit median 5.8 / max 10.0 s; hitter pins max 0; recovered 49/49
- balanced: pins added after the hit: max 0; h/w min after the hit 0.522; settle after the hit median 5.2 / max 7.6 s; hitter pins max 0; recovered 45/49

Worst non-wall cases for balanced (largest abs bias):
- t6 up400@quarter: bias -4.34, anchors 4, offsets -26.4 -8.8 +8.8 +26.4, impact 193.7 px/s, h/w at contact 0.9978, swing 5.09
- t6 shot10@quarter: bias -4.18, anchors 4, offsets -34.6 -17.1 -0.1 +17.2, impact 572.7 px/s, h/w at contact 0.9732, swing 21.15
- t6 shot0@quarter: bias +3.94, anchors 3, offsets -17.8 -0.1 +17.9, impact 573.8 px/s, h/w at contact 0.9699, swing 5.58
- t6 hit@quarter: bias +3.94, anchors 3, offsets -17.8 -0.1 +17.9, impact 573.8 px/s, h/w at contact 0.9699, swing 5.58
- t5 shot10@quarter: bias +3.92, anchors 4, offsets -15.9 +0.3 +15.6 +31.7, impact 522.2 px/s, h/w at contact 0.9675, swing 13.67
- t5 shot0@45: bias -3.92, anchors 4, offsets -31.6 -15.9 +0.0 +15.9, impact 537.9 px/s, h/w at contact 1.0000, swing 6.71
- t5 hit@45: bias -3.92, anchors 4, offsets -31.6 -15.9 +0.0 +15.9, impact 537.9 px/s, h/w at contact 1.0000, swing 6.71
- t5 shot0@quarter: bias +3.91, anchors 4, offsets -15.9 +0.0 +15.9 +31.6, impact 537.9 px/s, h/w at contact 1.0000, swing 6.72

# Native motion pass

[Motion Prompt](https://showheyohtaki.github.io/motion-prompt/) was reviewed at
`258f5f35016d1e2104aac9201f24df7a521cbe52`. The gallery, skill, bilingual
catalog, implementation notes and individual examples informed the choices
below. These are original NSH treatments, not ports of the Canvas demo code.
There is no installed skill, web runtime, or runtime dependency.

| Surface | Reference | Native treatment |
| --- | --- | --- |
| Page and tab change | [#057](https://showheyohtaki.github.io/motion-prompt/#057), [#060](https://showheyohtaki.github.io/motion-prompt/#060) | One sliding fill in the segmented bar, a short entrance on secondary pages. History directions slide 10 pt left/right; direct tabs move 5 pt up. The playback surface is deliberately not composited into page effects. |
| Detail, import, remove, change source | [#049](https://showheyohtaki.github.io/motion-prompt/#049) | Native dialog fade and a restrained 7 pt, 98.5% to 100% inner entrance; native modal focus and backdrop stay intact. |
| Episode drawer | [#050](https://showheyohtaki.github.io/motion-prompt/#050) | Native layout animation plus a short side reveal; the player is a stable sibling, not replaced. The exit stops taking pointer/accessibility input immediately. Reopening cancels the pending unmount. |
| Player popovers | [#055](https://showheyohtaki.github.io/motion-prompt/#055) | Small origin-aware rise, settle and fade; line/speed/volume content is mutually exclusive even during handoff. Drag values are never animated. |
| Feedback | [#056](https://showheyohtaki.github.io/motion-prompt/#056), [#061](https://showheyohtaki.github.io/motion-prompt/#061), [#070](https://showheyohtaki.github.io/motion-prompt/#070), [#072](https://showheyohtaki.github.io/motion-prompt/#072) | Toast entrance; selection color/press transitions; native indicator only during waiting; empty/result panes fade as a unit, never list items on every refresh. |

Movement and continuous spinners are disabled when NSH reports the system's
reduced motion setting. Most native timings are 120–190 ms. A scrub or media
progress event never triggers these motions.

`nsh test` exercises route reversal/focus, drawer interruption/reduced motion,
mutually exclusive player panels and existing app entry points. The NSH native
animation-graph test with a simulated Windows viewport actually sampled
intermediate `[opacity, x]` values `[0.757, 4.667]` (forward) and
`[0.63, -7.108]` (back), settling at `[1, 0]`. Reduced motion immediately
returned `[1, 0]`. These are engine samples rather than screenshots or
measurements from a physical Windows display.

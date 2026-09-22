# Atlas-Icon

Erzeugt am 22. September 2026 mit dem eingebauten ImageGen-Werkzeug. Finaler Master: `atlas-icon-final.png`; erster Entwurf: `atlas-icon-source.png`; Xcode-Varianten in `AtlasLayouts/Assets.xcassets/AtlasIcon.appiconset`. Größen werden mit macOS `sips` ausschließlich für die Asset-Verpackung herunterskaliert, Transparenz bleibt erhalten.

Prompt:
> Use case: logo-brand. Asset type: production macOS Dock app icon for Atlas, a private personal workspace for multiple life domains. Create ONE exceptionally polished macOS icon, straight-on, square 1024x1024 canvas, genuinely transparent outside a large softly rounded superellipse tile, tile inset about 10% of canvas. Deep cobalt blue ceramic/glass tile with refined shallow dimensionality, restrained top-left lighting. Center a bold beautifully proportioned ivory stylized capital A made from two clean sweeping paths, with one tiny ice-blue circular waypoint integrated at the apex. Atlas suggests orientation and connected life areas. Precise simple silhouette legible at 32 px, sophisticated and quiet, premium native Mac app craft. No dog, paw, pet imagery, map illustration, globe clutter, text labels, mockup, desktop, badge, or watermark. The mark is the only foreground element; no long dramatic shadows. Real alpha transparency around the icon.


Anpassung für die automatische macOS-Maske, ebenfalls mit dem eingebauten ImageGen-Werkzeug:
> Edit this Atlas application icon for the modern macOS automatic icon mask. Preserve the exact ivory two-stroke Atlas A/waypoint symbol, its beautiful shape and lighting, and the cobalt blue palette. ONE change: turn the whole background into a completely OPAQUE FULL-BLEED SQUARE blue canvas, edge to edge, corners filled in blue, no transparency, no rounded tile boundary, no inset margins, no surrounding frame, no external drop shadow. Smooth blue gradient darker lower right and lighter upper left. The OS supplies the rounded square shape. Center the same mark at about 65% of the canvas height so it reads boldly at small sizes. Square icon asset only, no mockup, no text. 1024x1024 preferred.

Referenz für die vom System angewendete Form: [Apple – App icons](https://developer.apple.com/design/human-interface-guidelines/app-icons). Build 2 verwendet einen neuen Ressourcennamen AtlasIcon, damit die geänderte Ressource von der ersten Icon-Fassung unterscheidbar ist.

Bei der lokalen Bereitstellung hielt macOS zunächst an der ersten Icon-Fassung mit zusätzlicher dunkler Platte fest. Nach gezielter Neuregistrierung ausschließlich von `build/Atlas.app` mit `lsregister -f` und App-Neustart lieferte `NSRunningApplication.icon` das Atlas-Zeichen ohne diese zusätzliche dunkle Platte. Kein Zurücksetzen des gesamten Icon-Caches und kein Dock-Neustart.

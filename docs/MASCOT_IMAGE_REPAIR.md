# Repararea imaginii pentru privirea în jos

Asset folosit: `Grigoras Mascota/assets/grigoras_jos_reparat.png`.
Originalul `grigoras_jos._no.bg.png` a fost păstrat. Acesta avea o gaură transparentă de 1524 de pixeli în interiorul conturului mâinii din dreapta imaginii (x347–381, y274–339). În aplicație se vedea fundalul prin mână.

Imaginea nouă a fost editată cu instrumentul ImageGen integrat și conectată la `MascotMood.down`. Fundalul rămâne transparent. Testul `test/down_pose_asset_test.dart` verifică opacitatea ambelor mâini și transparența exteriorului.

Prompt folosit:

> Use case: precise-object-edit. Edit target: the provided existing transparent hamster desktop mascot PNG. Repair ONLY the accidentally transparent interior of the hamster's small hand/forearm on the RIGHT SIDE OF THE IMAGE (hamster's left hand hanging beside orange vest). Its black contour exists but interior was erased by background removal: fill it with opaque pale warm cream fur matching the other hand on the left side of the image, with subtle same-style shading. Preserve exact character identity, downward gaze, blue sunglasses, face, hair, orange jacket, pose, feet, tail, outline and framing. Keep BOTH hands fully present and opaque. Do not remove white or pale fur as background. Keep genuinely transparent exterior background. No text, no new objects. Match original artwork as closely as possible; do not redesign.

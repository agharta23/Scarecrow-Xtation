<img src="assets/logo_header.png" width="220" alt="Scarecrow">

# Scarecrow Xtation

App gratuita para manejar consolas X18 / XR18 (XR16 y XR12, en prueba), con subgrupos propios para las mezclas de
monitoreo. Acá está el código y el armado de la versión para **iPhone y iPad**, que está **en prueba**.

*Free app to control X18 / XR18 mixers (XR16 and XR12 in beta), with its own subgroups for monitor mixes. This is the
source code and the build of the **iPhone and iPad** version, which is **in beta**.*

App independiente. Sin relación con Behringer ni Midas. / *Independent app. Not affiliated with Behringer or Midas.*

Se puede usar, modificar y compartir gratis, sin venderla y dejando el logo de Scarecrow: ver [LICENSE.txt](LICENSE.txt).
*Free to use, modify and share; not for sale, and the Scarecrow logo must stay: see [LICENSE.txt](LICENSE.txt).*

---

## Versión modificada: antilarsen / *Version modifiée : anti-larsen*

Basado en Scarecrow Xtation, de Scarecrow. Esta copia agrega un **antilarsen** (menú → Antilarsen), portado del
programa en Python de Guillaume Celicourt (`antilarsen_geq.py` / `antilarsen.py`, probado en una XR12).

*Basée sur Scarecrow Xtation, de Scarecrow. Cette copie ajoute un **anti-larsen** (menu → Anti-larsen).*

- **Aux 1 à 4** : FX 3 et FX 4 deviennent des Dual GEQ en insertion (bus 1 = FX 3 A, 2 = FX 3 B, 3 = FX 4 A,
  4 = FX 4 B), installés sans demander, insertions toujours rallumées. FX 1 et FX 2 ne sont jamais touchés.
  Creux en cloche : -6 dB, puis -2 dB tant que ça accroche (-10 au plus), voisines à moitié, retour 0,5 s,
  anti-pompage.
- **Main (LR)** : creux étroits (Q 10) dans les bandes libres de l'EQ paramétrique du LR, avec retour.
- **Sonnage** : creux fixes dans l'EQ paramétrique de la tranche (le 31 bandes reste libre), gardés d'une fois à l'autre.
- La console n'a qu'un RTA : sa source fait le tour des sorties surveillées. Une seule appli anti-larsen à la fois.
- Code : `lib/logic/larsen_detector.dart`, `lib/logic/anti_larsen.dart`, `lib/screens/anti_larsen_screen.dart`.
- Android et PC Windows : `.github/workflows/android.yml` et `windows.yml` (téléchargement dans Releases).
- Interface en français ajoutée (`lib/logic/lang_fr.dart`), en plus de l’espagnol et de l’anglais.

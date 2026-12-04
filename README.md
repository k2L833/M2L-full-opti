# M2L Opti

Optimiseur PC pour Windows 10 et 11 — made by vxng.

## Télécharger

Va dans **[Releases](https://github.com/k2L833/M2L-full-opti/releases/latest)** et télécharge `M2L Opti Setup x.x.x.exe`, puis lance-le.
L'installateur retire automatiquement l'ancienne version. Ensuite, M2L Opti se met à jour tout seul.

## Fonctions

- **Buffer** : graphe des modules d'optimisation et **Opti auto** en un clic (point de restauration d'abord, chaque réglage réversible).
- **Game Booster** : ferme les applis inutiles, met les services de fond en pause, plan Performances optimales, priorité haute pour ton jeu. Tout est restauré à l'arrêt.
- **Nettoyage** : fichiers temporaires, caches Windows Update, navigateurs, Discord, programmes au démarrage.
- **Applis** : installation en un clic (Steam, Discord, HWiNFO, 7-Zip…) et retrait des applis préinstallées inutiles.
- **Matériel** : capteurs GPU NVIDIA, RAM (alerte XMP/EXPO), santé des disques, réparations Windows (SFC, DISM…).
- **Diagnostic** : écrans bleus, arrêts brutaux et applis qui plantent sur 30 jours, avec conseils.
- **Arrière-plan** : icône près de l'horloge, nettoyage RAM automatique, lancement au démarrage de Windows.

## Premier lancement

Windows peut afficher « Windows a protégé votre ordinateur » : clique **Informations complémentaires** puis **Exécuter quand même**.

## Pour les développeurs

- `app/` : application Windows (Electron) · `engine/` : moteur PowerShell et interface · `build/` : construction de l'installateur
- Publier une version : ajouter `build/notes/X.Y.Z.md` et mettre `X.Y.Z` dans `version.txt` sur `main`. Le robot GitHub (`.github/workflows/release.yml`) construit et publie l'installateur.

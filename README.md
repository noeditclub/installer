# Installer No Edit Club

Ce dépôt ne contient que les deux fichiers qui installent l'outil de montage du bootcamp No Edit Club. Le code de l'outil reste privé : l'installation le télécharge avec ton compte GitHub, une fois que tu as accepté l'invitation du bootcamp.

## Mac ou Linux

Ouvre le Terminal et colle cette ligne.

```bash
curl -fsSL https://raw.githubusercontent.com/noeditclub/installer/main/install.sh | bash
```

## Windows 10 ou 11

Ouvre PowerShell et colle cette ligne.

```powershell
irm https://raw.githubusercontent.com/noeditclub/installer/main/install.ps1 -OutFile "$env:TEMP\noeditclub-install.ps1"; powershell -ExecutionPolicy Bypass -File "$env:TEMP\noeditclub-install.ps1"
```

L'ordinateur redémarre une fois. Colle ensuite la même ligne une seconde fois.

## Ce que font ces fichiers

- Ils installent Node, git et l'outil GitHub dans ton dossier personnel (`~/.flick/outils`), sans droit d'administrateur, sauf quelques bibliothèques système sous Linux (ton mot de passe est demandé une fois).
- Ils te demandent de relier ton compte GitHub, puis téléchargent l'outil dans `~/Flick`.
- Sous Windows, ils installent d'abord WSL (le Linux intégré à Windows, fourni par Microsoft).

Tu peux relire les deux fichiers avant de les lancer. Aucune clé ni aucun mot de passe n'y figure.

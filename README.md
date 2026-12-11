# Rafale IR

Mini appli iPhone pour le dongle infrarouge USB-C ElkSmart / Ocrustar
(« 5th-Gen Smart IR Blaster »). Elle envoie le code Power du vidéoprojecteur
Epson en rafale, dès que le dongle est branché.

- Gros bouton **ALLUMER** : le code part 10 fois d'affilée (1 à 20, réglable) dans un seul message,
  comme un doigt gardé sur la télécommande. Le projecteur y voit un seul appui :
  il ne peut pas s'allumer puis s'éteindre. Un « mode secours » envoie des appuis séparés.
- **Éteindre** : 2 appuis à 1,3 s d'écart (Epson demande de confirmer).
- **1 appui** : un seul envoi, pour tester.
- **Allumer dès que le dongle est branché** (activé par défaut).
- **Écran retourné** : pour viser avec le bas du téléphone (activé par défaut).
- Autre appareil NEC : réglable dans Réglages (device / subdevice / fonction).

## Comment ça marche

Sur iPhone, le dongle n'utilise pas l'audio : c'est un accessoire Apple (iAP2)
qui parle le protocole `com.OCRUSTAR.protocol`. Le format des trames vient de
l'analyse publiée dans
[ariemeir/infrared-reverse-engineering-iphone-remote-app](https://github.com/ariemeir/infrared-reverse-engineering-iphone-remote-app)
et [deadboy18/Ocrustar-USB-IR](https://github.com/deadboy18/Ocrustar-USB-IR).
Le code de cette appli est écrit à partir de cette description.

`tools/encode.py` calcule les mêmes octets en Python et vérifie l'encodeur
contre les valeurs publiées.

## Construire

Avec un Mac : `brew install xcodegen && xcodegen generate`, ouvrir
`Rafale.xcodeproj`, choisir ton équipe (compte Apple gratuit) et lancer sur l'iPhone.

Sans Mac : pousser ce dossier sur GitHub. L'action « Construire l'appli (IPA) »
produit `Rafale.ipa`, à installer avec Sideloadly (Windows ou Mac) et un compte
Apple gratuit. Avec un compte gratuit, l'appli doit être réinstallée tous les 7 jours.

Ferme complètement Ocrustar avant d'utiliser Rafale : une seule appli à la fois
peut parler au dongle.

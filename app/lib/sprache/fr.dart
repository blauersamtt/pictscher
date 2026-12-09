// Französisch. Schlüssel ist der deutsche Text, wie er im Code steht (siehe sprache.dart).
// Schweizer Schreibweise: kein Abstand vor ? und !, «Guillemets» ohne Abstand.
const fr = <String, String>{
  // Verbindung und Fehler
  'Der Server ist gerade nicht erreichbar.': "Le serveur est injoignable pour le moment.",
  'Fehler {status}': "Erreur {status}",
  'Unter {adresse} antwortet kein Pictscher-Server. Stimmt die Adresse, und ist das Handy im selben Netz?':
      "Aucun serveur Pictscher ne répond à {adresse}. L'adresse est-elle juste, et le téléphone est-il sur le même réseau?",
  'Der Server hat kein Token geschickt. Ist er auf dem neusten Stand?': "Le serveur n'a pas envoyé de jeton. Est-il à jour?",
  'Pictscher ist gerade nicht erreichbar. Bist du im Heimnetz oder mit Tailscale verbunden?':
      "Pictscher est injoignable pour le moment. Es-tu sur le réseau de la maison ou connecté à Tailscale?",
  'Das NAS ist gerade nicht erreichbar. Du siehst nur die Fotos auf dem Handy.':
      "Le NAS est injoignable pour le moment. Tu ne vois que les photos du téléphone.",
  'Nochmal': "Réessayer",
  'Nochmal versuchen': "Réessayer",
  'Abbrechen': "Annuler",
  'OK': "OK",
  'Name': "Nom",

  // Backup im Hintergrund
  'Kein Netz.': "Pas de réseau.",
  'Pausiert: Deine Regeln erlauben im WLAN gerade kein Backup.':
      "En pause : tes règles n'autorisent pas de sauvegarde en Wi-Fi pour le moment.",
  'Pausiert: Deine Regeln erlauben im WLAN ohne Ladekabel gerade kein Backup.':
      "En pause : tes règles n'autorisent pas de sauvegarde en Wi-Fi sans chargeur pour le moment.",
  'Pausiert: Deine Regeln erlauben über mobile Daten gerade kein Backup.':
      "En pause : tes règles n'autorisent pas de sauvegarde avec les données mobiles pour le moment.",
  'Pausiert: Deine Regeln erlauben über mobile Daten ohne Ladekabel gerade kein Backup.':
      "En pause : tes règles n'autorisent pas de sauvegarde avec les données mobiles sans chargeur pour le moment.",
  'Backup ist aus.': "La sauvegarde est désactivée.",
  'Nicht angemeldet.': "Non connecté.",
  'Kein Album gewählt.': "Aucun album choisi.",
  'Pictscher darf nicht auf deine Fotos zugreifen.': "Pictscher n'a pas accès à tes photos.",
  'Läuft schon.': "Déjà en cours.",
  'Server nicht erreichbar.': "Serveur injoignable.",
  'Kein eigener Bereich auf dem Server gefunden.': "Aucun espace personnel trouvé sur le serveur.",
  'Pausiert.': "En pause.",
  '{name}: Datei nicht lesbar (liegt sie nur in der Cloud?)': "{name} : fichier illisible (est-il seulement dans le cloud?)",
  'übersprungen': "ignoré",
  'Abgemeldet: bitte neu anmelden.': "Déconnecté : reconnecte-toi.",
  'Verbindung verloren.': "Connexion perdue.",
  '{n} neu gesichert': "{n} nouveaux sauvegardés",
  '{n} waren schon da': "{n} déjà présents",
  '{n} nicht gesichert': "{n} non sauvegardés",
  'Alles gesichert.': "Tout est sauvegardé.",
  '{meldung} Zuletzt: {fehler}': "{meldung} Dernière erreur : {fehler}",
  'Die Datei ist nicht lesbar (liegt sie nur in einer Cloud?).': "Le fichier est illisible (est-il seulement dans un cloud?).",
  'Nicht gesichert.': "Non sauvegardé.",

  // Handy-Alben
  'Ohne Album': "Sans album",
  'Auf diesem Handy': "Sur ce téléphone",
  'Handy-Alben zeigen': "Afficher les albums du téléphone",
  'Dafür braucht Pictscher Zugriff auf deine Fotos.': "Pour cela, Pictscher doit pouvoir accéder à tes photos.",
  'Erlauben': "Autoriser",
  'Keine Fotos auf diesem Gerät.': "Aucune photo sur cet appareil.",
  '1 Foto': "1 photo",
  '{n} Fotos und Videos': "{n} photos et vidéos",
  'Alles auf dem NAS gesichert.': "Tout est sauvegardé sur le NAS.",
  '{n} noch nicht auf dem NAS gesichert.': "{n} pas encore sauvegardés sur le NAS.",

  // Anmelden
  'Bitte alle drei Felder ausfüllen.': "Remplis les trois champs.",
  'Willkommen bei Pictscher': "Bienvenue sur Pictscher",
  'Verbinde die App mit deinem NAS. Die Adresse ist dieselbe, mit der du Pictscher im Browser öffnest.':
      "Connecte l'app à ton NAS. L'adresse est la même que celle que tu utilises pour ouvrir Pictscher dans le navigateur.",
  'Adresse': "Adresse",
  'Benutzername': "Nom d'utilisateur",
  'Passwort': "Mot de passe",
  'Anmelden': "Se connecter",
  'Unterwegs verbindet sich die App automatisch über Tailscale, wenn die Adresse in Pictscher unter Einstellungen › Erreichbarkeit eingetragen ist.':
      "En déplacement, l'app se connecte automatiquement via Tailscale si l'adresse Tailscale est enregistrée dans les réglages de Pictscher.",

  // Backup-Seite
  'Backup fehlgeschlagen: {fehler}': "Échec de la sauvegarde : {fehler}",
  'Dieses Album sichern': "Sauvegarder cet album",
  'Ziel auf dem NAS': "Destination sur le NAS",
  'Ziel für {album}': "Destination pour {album}",
  'Zurück zum Standard ({ziel})': "Revenir à la destination par défaut ({ziel})",
  'Nach Jahr und Monat ordnen': "Classer par année et par mois",
  'z. B. …/2026/12': "p. ex. …/2026/12",
  'Meine Fotos': "Mes photos",
  'Gewählter Ordner': "Dossier choisi",
  '{ziel} › Jahr › Monat': "{ziel} › Année › Mois",
  'Suche gesicherte Fotos …': "Recherche des photos sauvegardées…",
  'Platz freigeben': "Libérer de l'espace",
  'Das NAS ist gerade nicht erreichbar. Platz freigeben geht nur, wenn Pictscher nachsehen kann.':
      "Le NAS est injoignable pour le moment. Pour libérer de l'espace, Pictscher doit pouvoir vérifier.",
  'Prüfe {i} von {n} …': "Vérification {i} sur {n}…",
  'Das Prüfen hat nicht geklappt: {fehler}': "La vérification a échoué : {fehler}",
  'Auf dem Handy liegen keine Fotos, die schon sicher auf dem NAS sind.':
      "Aucune photo du téléphone n'est déjà en sécurité sur le NAS.",
  'Platz freigeben?': "Libérer de l'espace?",
  'Ein Foto ({groesse}) liegt sicher auf dem NAS. Es wird vom Handy entfernt und bleibt auf dem NAS. Android fragt gleich noch einmal nach; ab Android 11 lässt es sich 30 Tage lang aus dem Papierkorb des Handys zurückholen.':
      "Une photo ({groesse}) est en sécurité sur le NAS. Elle sera retirée du téléphone et restera sur le NAS. Android va encore te demander de confirmer; dès Android 11, tu peux la récupérer pendant 30 jours dans la corbeille du téléphone.",
  '{n} Fotos und Videos ({groesse}) liegen sicher auf dem NAS. Sie werden vom Handy entfernt und bleiben auf dem NAS. Android fragt gleich noch einmal nach; ab Android 11 lassen sie sich 30 Tage lang aus dem Papierkorb des Handys zurückholen.':
      "{n} photos et vidéos ({groesse}) sont en sécurité sur le NAS. Elles seront retirées du téléphone et resteront sur le NAS. Android va encore te demander de confirmer; dès Android 11, tu peux les récupérer pendant 30 jours dans la corbeille du téléphone.",
  'Vom Handy entfernen': "Retirer du téléphone",
  '{n} vom Handy entfernt.': "{n} retirés du téléphone.",
  '{n} GB': "{n} Go",
  '{n} MB': "{n} Mo",
  '{n} KB': "{n} Ko",
  'Backup': "Sauvegarde",
  'Automatisches Backup ist an': "Sauvegarde automatique activée",
  'Automatisches Backup ist aus': "Sauvegarde automatique désactivée",
  'Neue Fotos aus den gewählten Alben landen etwa alle 15 Minuten auf dem NAS, auch wenn die App zu ist. Was du auf dem Handy löschst, bleibt auf dem NAS.':
      "Les nouvelles photos des albums choisis arrivent sur le NAS environ toutes les 15 minutes, même quand l'app est fermée. Ce que tu supprimes du téléphone reste sur le NAS.",
  'Schalte das Backup ein, damit neue Fotos von selbst auf dem NAS landen.':
      "Active la sauvegarde pour que les nouvelles photos arrivent toutes seules sur le NAS.",
  'Zuletzt: {zeit}': "Dernière sauvegarde : {zeit}",
  '{n} gesichert': "{n} sauvegardés",
  '{n} noch offen': "{n} en attente",
  '{i} von {n}': "{i} sur {n}",
  'Sichert …': "Sauvegarde…",
  'Jetzt sichern': "Sauvegarder maintenant",
  'Zugriff auf Fotos erlauben': "Autoriser l'accès aux photos",
  'Pictscher braucht Zugriff auf deine Fotos und Videos, um sie zu sichern.':
      "Pictscher doit pouvoir accéder à tes photos et vidéos pour les sauvegarder.",
  'Alben': "Albums",
  'Ziel und Ordnung': "Destination et classement",
  'Wann sichern': "Quand sauvegarder",
  'Fotos': "Photos",
  'Videos': "Vidéos",
  '«Beim Laden»: nur wenn das Handy am Ladekabel hängt. So schonst du Akku und Datenvolumen.':
      "«En charge» : seulement quand le téléphone est branché. Tu ménages ainsi ta batterie et tes données mobiles.",
  'Speicher': "Stockage",
  'Entfernt Fotos vom Handy, die nachweislich sicher auf dem NAS liegen.':
      "Retire du téléphone les photos dont la présence sur le NAS a été vérifiée.",
  'gerade eben': "à l'instant",
  'vor {n} Min.': "il y a {n} min",
  'vor {n} Std.': "il y a {n} h",
  '1 Datei': "1 fichier",
  '{n} Dateien': "{n} fichiers",
  'Immer': "Toujours",
  'Beim Laden': "En charge",
  'Nie': "Jamais",
  'WLAN': "Wi-Fi",
  'Mobile Daten': "Données mobiles",

  // Betrachter
  'nur Handy': "téléphone seulement",
  'Handy und NAS': "téléphone et NAS",
  'NAS': "NAS",
  'Datei': "Fichier",
  'Das Original liess sich nicht laden.': "Impossible de charger l'original.",
  'Teilen hat nicht geklappt.': "Le partage n'a pas fonctionné.",
  'Keine App zum Bearbeiten gefunden.': "Aucune app trouvée pour modifier.",
  'Auf dem NAS gesichert.': "Sauvegardé sur le NAS.",
  'Vom NAS löschen?': "Supprimer du NAS?",
  'Das Foto kommt auf dem NAS in den Papierkorb. Auf dem Handy bleibt es.':
      "La photo va dans la corbeille du NAS. Elle reste sur le téléphone.",
  'Das Foto kommt auf dem NAS in den Papierkorb und lässt sich dort 30 Tage lang zurückholen.':
      "La photo va dans la corbeille du NAS, où tu peux la récupérer pendant 30 jours.",
  'Löschen': "Supprimer",
  'Diashow': "Diaporama",
  'Kein Favorit mehr': "Retirer des favoris",
  'Favorit': "Favori",
  'Teilen': "Partager",
  'Mehr': "Plus",
  'Bearbeiten mit …': "Modifier avec…",
  'Jetzt aufs NAS sichern': "Sauvegarder sur le NAS maintenant",
  'Vom Handy löschen': "Supprimer du téléphone",
  'Vom NAS löschen': "Supprimer du NAS",
  'Dieses Video lässt sich hier nicht abspielen.': "Impossible de lire cette vidéo ici.",

  // Mehr
  'Abmelden?': "Se déconnecter?",
  'Das Backup hält an, bis du dich wieder anmeldest. Deine Fotos auf dem NAS bleiben, wie sie sind.':
      "La sauvegarde s'arrête jusqu'à ce que tu te reconnectes. Tes photos sur le NAS restent telles quelles.",
  'Abmelden': "Se déconnecter",
  'Admin': "Admin",
  'Nicht verbunden': "Non connecté",
  'Verbunden': "Connecté",
  'Weder Heimnetz noch Tailscale erreichbar': "Ni le réseau de la maison ni Tailscale ne sont joignables",
  'Neu verbinden': "Se reconnecter",
  'Bekannte Adressen:': "Adresses connues :",
  'Sprache': "Langue",
  'Automatisch': "Automatique",
  'Pictscher · ein zerokool-Projekt': "Pictscher · un projet zerokool",

  // Ordner
  'Ordner': "Dossiers",
  'Auf dem NAS': "Sur le NAS",
  'Nur für dich': "Rien que pour toi",
  'Für alle im Haushalt': "Pour tout le foyer",
  'Eingebundener Ordner': "Dossier lié",
  'Eingebundener Ordner, nur ansehen': "Dossier lié, lecture seule",
  'Mit dir geteilt': "Partagé avec toi",
  'Von {name} geteilt': "Partagé par {name}",
  'Neuer Ordner': "Nouveau dossier",
  'Anlegen': "Créer",
  'Ordner umbenennen': "Renommer le dossier",
  'Umbenennen': "Renommer",
  'Verschieben nach …': "Déplacer vers…",
  'Verschoben nach {name}.': "Déplacé vers {name}.",
  'Ordner löschen?': "Supprimer le dossier?",
  '«{name}» kommt mit allem Inhalt in den Papierkorb. Dort lässt er sich 30 Tage lang wiederherstellen.':
      "«{name}» va dans la corbeille avec tout son contenu. Tu peux l'y restaurer pendant 30 jours.",
  'In den Papierkorb': "Mettre à la corbeille",
  'Foto löschen?': "Supprimer la photo?",
  '{n} Fotos löschen?': "Supprimer {n} photos?",
  'Es kommt in den Papierkorb und lässt sich dort wiederherstellen.': "Elle va dans la corbeille, où tu peux la restaurer.",
  'Sie kommen in den Papierkorb und lassen sich dort wiederherstellen.':
      "Elles vont dans la corbeille, où tu peux les restaurer.",
  'Lade hoch: {i} von {n}': "Envoi : {i} sur {n}",
  '{n} hochgeladen': "{n} envoyés",
  '{n} nicht möglich': "{n} impossibles",
  '{n} gewählt': "{n} sélectionnés",
  'Verschieben': "Déplacer",
  'Vom Handy hochladen': "Envoyer depuis le téléphone",
  'Grössere Bilder': "Images plus grandes",
  'Kleinere Bilder': "Images plus petites",
  'Dieser Ordner ist leer. Lege oben einen Unterordner an oder lade Fotos vom Handy hoch.':
      "Ce dossier est vide. Crée un sous-dossier en haut ou envoie des photos depuis le téléphone.",
  'Dieser Ordner ist leer.': "Ce dossier est vide.",
  'Keine Unterordner.': "Aucun sous-dossier.",
  'Hierhin: {name}': "Ici : {name}",
  'Hier darfst du nichts ablegen': "Tu ne peux rien déposer ici",

  // Zeitleiste und Kacheln
  'Ohne Datum': "Sans date",
  'Auch die Fotos auf diesem Handy hier zeigen?': "Afficher aussi ici les photos de ce téléphone?",
  'Noch keine Fotos. Lade welche hoch oder schalte das Backup ein.':
      "Pas encore de photos. Envoies-en ou active la sauvegarde.",
  '{n} nur auf dem Handy': "{n} seulement sur le téléphone",
  'Nur auf dem Handy, noch nicht gesichert': "Seulement sur le téléphone, pas encore sauvegardé",
  'Auf dem Handy und auf dem NAS': "Sur le téléphone et sur le NAS",
  'Nur auf dem NAS': "Seulement sur le NAS",
  'dein Ordner': "ton dossier",
  'Gemeinsamer Ordner': "Dossier partagé",
  'Handy-Backups': "Sauvegardes du téléphone",
};

---
lang: fr
help-title: Aide de Shuttle OSS
help-description: Installez, configurez et utilisez Shuttle OSS avec un ShuttleXpress, un ShuttlePRO v2 ou un ShuttlePRO v1.
guide-title: Guide d’utilisation de Shuttle OSS
contents-label: Sommaire
---

# Guide d’utilisation de Shuttle OSS {#shuttle-oss-user-guide}

> Shuttle OSS[^oss] est un pilote indépendant et non officiel pour les appareils de [Contour Design](https://www.contourdesign.eu/).
> L’auteur de ce projet n’est pas affilié à Contour Design.
> Le logiciel est fourni **en l’état**, sans aucune garantie, sous licence MIT.

## Configuration requise {#requirements}

- Un Mac avec puce Apple ou processeur Intel sous macOS 15 Sequoia ou version ultérieure.
- Un **ShuttleXpress**, un **ShuttlePRO v2** ou un **ShuttlePRO v1** de Contour Design connecté en USB. L’app conserve des affectations distinctes pour chaque modèle.
- L’autorisation d’accès aux fonctionnalités d’accessibilité pour **Shuttle OSS Driver**. Elle lui permet de simuler des frappes au clavier, de saisir du texte, de reproduire des actions de la souris et d’exécuter des commandes système. Vous pouvez configurer les affectations et suivre l’activité de l’appareil avant d’accorder cet accès.

Les modèles **ShuttleXpress** et **ShuttlePRO v2** ont été testés sur des Mac avec processeur Intel et des Mac avec puce Apple. Le **ShuttlePRO v1** est également pris en charge, mais les essais sur un appareil de ce modèle restent à faire.

## Installation et mise à jour {#install-and-update}

Si vous utilisez le pilote officiel de Contour, exportez les profils que vous souhaitez conserver avant de changer de pilote. Vous trouverez la liste des formats de fichiers dans la section **Importer les réglages du pilote officiel**. Quittez le logiciel officiel, utilisez son programme de désinstallation s’il est fourni et suivez les instructions de redémarrage.

1. Choisissez **menu Pomme → À propos de ce Mac**. Si vous voyez la mention **Puce** suivie du nom d’une puce Apple, téléchargez **Shuttle OSS (Apple silicon).dmg**. Si la mention **Processeur** indique un modèle Intel, téléchargez **Shuttle OSS (Intel).dmg**. Si vous avez téléchargé une archive ZIP depuis GitHub Actions, décompressez-la d’abord. [Identifier la puce de votre Mac](https://support.apple.com/en-us/116943)
2. Ouvrez le fichier DMG et faites glisser **Shuttle OSS** sur le raccourci **Applications**. Les deux versions installent la même app et utilisent les mêmes préférences et affectations.
3. Éjectez l’image disque. Dans le Finder, ouvrez le dossier **Applications**, puis **Shuttle OSS**.
4. Branchez votre Shuttle et vérifiez que la mention **Connecté** s’affiche à côté de votre modèle dans les réglages.
5. Accordez les autorisations décrites ci-dessous, puis placez l’app cible au premier plan et testez une commande à laquelle vous avez affecté une action.

Les versions compilées par GitHub Actions portent une signature ad hoc. Si macOS bloque la première ouverture et que vous faites confiance à la version téléchargée, accédez à **Réglages Système → Confidentialité et sécurité** après la tentative d’ouverture. Cliquez sur **Ouvrir quand même**, puis confirmez. [Guide Apple sur l’ouverture des apps téléchargées](https://support.apple.com/en-us/102445)

Pour mettre à jour Shuttle OSS, quittez le pilote depuis la barre des menus ou arrêtez-le dans **Réglages du pilote…**. Quittez l’app de réglages, reprenez les étapes d’installation du fichier DMG et choisissez **Remplacer** lorsque le Finder vous le propose. Si votre ancienne version fonctionnait avec un seul processus, ouvrez les réglages une fois après la mise à jour pour conserver votre choix de lancement à l’ouverture de session. macOS peut vous demander d’autoriser à nouveau l’accès aux fonctionnalités d’accessibilité pour le pilote intégré ou après la mise à jour d’une version portant une signature ad hoc. [Exigences d’Apple en matière de signature de code](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/)

Pour remplacer une ancienne version du pilote indépendant **Contour Shuttle**, désactivez l’option **Lancer à l’ouverture de session**, quittez l’app et placez-la dans la corbeille. Installez **Shuttle OSS** et réactivez **Lancer à l’ouverture de session** si nécessaire. Les deux apps utilisent le même identifiant de paquet, ce qui permet de conserver vos affectations et vos préférences.

## Autorisations et fonctionnement en arrière-plan {#permissions-and-background-use}

### Accessibilité {#accessibility}

Dans la fenêtre de configuration, choisissez **Demander l’accès…**, puis ouvrez **Accessibilité** et activez **Shuttle OSS Driver**. Si le pilote ne figure pas dans la liste, choisissez **Copier le chemin du dossier du pilote** dans la fenêtre de configuration, puis **Ouvrir Accessibilité…**. Dans la liste Accessibilité, cliquez sur **+**, appuyez sur **Maj–Commande–G** et collez le chemin du dossier. Sélectionnez **Shuttle OSS Driver**, cliquez sur **Ouvrir**, puis activez le pilote. [Guide Apple sur les autorisations d’accessibilité](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac)

Le pilote prend en compte l’autorisation dès que vous l’accordez. Si l’accès est toujours indiqué comme désactivé, choisissez **Relancer après avoir autorisé l’accès**, puis cliquez sur **Terminé** une fois l’accès activé. Choisissez **Configurer plus tard** pour continuer à modifier vos affectations. Pour reprendre la configuration, cliquez sur **Configurer…** dans la bannière des réglages ou choisissez **Réglages du pilote… → Configurer l’accessibilité…**.

### Surveillance de l’entrée {#input-monitoring}

Si macOS demande l’autorisation de surveiller les entrées de l’appareil USB, activez **Shuttle OSS Driver** dans **Réglages Système → Confidentialité et sécurité → Surveillance de l’entrée**. Arrêtez le pilote dans **Réglages du pilote…**, puis rouvrez Shuttle OSS. [Guide Apple sur la surveillance de l’entrée](https://support.apple.com/guide/mac-help/mchl4cedafb6/mac)

### Lancement à l’ouverture de session {#launch-at-login}

**Shuttle OSS Driver** s’exécute en arrière-plan pendant votre session. Choisissez **Shuttle OSS → Réglages…** ou appuyez sur **⌘,** pour ouvrir les réglages du pilote, puis activez **Lancer à l’ouverture de session**. Si une autorisation est en attente, cliquez sur **Ouvrir les réglages d’ouverture de session…** et cherchez Shuttle OSS dans **Réglages Système → Général → Ouverture et extensions**. [Guide Apple sur les éléments d’ouverture et les extensions](https://support.apple.com/en-gb/guide/mac-help/mtusr003/mac)

Le pilote continue de fonctionner lorsque vous fermez la fenêtre des réglages ou quittez l’app de réglages. Dans **Réglages du pilote…**, réglez **Afficher l’icône dans la barre des menus** sur **Si un appareil est connecté**, **Toujours** ou **Jamais**. Par défaut, l’option **Si un appareil est connecté** affiche l’icône tant qu’au moins un Shuttle est branché. Pour rouvrir les réglages, utilisez cette icône si elle est visible, le Finder ou le raccourci **Contrôle–Option–Commande–S**. Pour modifier le raccourci ou arrêter le pilote, ouvrez **Réglages du pilote…**.

### Icônes du Dock et du Finder {#dock-and-finder-icons}

Dans **Apparence → Icône du Dock**, choisissez une icône pour l’app de réglages ou sélectionnez **Selon les appareils connectés**. La sélection automatique privilégie l’icône du ShuttlePRO v2, puis celle du ShuttlePRO v1 et enfin l’icône standard du ShuttleXpress. Choisissez **ShuttleXpress (variante)** pour afficher un gros plan de la molette du Xpress. La barre des menus utilise le même symbole pour le ShuttlePRO v1 et le ShuttleXpress. Le Finder affiche l’icône du Pro v2 fournie avec l’app.

## Utilisation de l’app {#use-the-app}

Dans la barre des menus de macOS, choisissez **Aide → Aide de Shuttle OSS** pour consulter ce guide hors ligne.

Les captures d’écran montrent l’interface en anglais avec des exemples d’appareils et de profils d’app.

![ShuttlePRO v2 en vue Schéma. Le bouton 3 est sélectionné sur l’appareil et son raccourci clavier s’affiche dans l’inspecteur.](images/pro-v2-mapping.png)

### Affecter une action à une commande {#map-a-control}

1. Sélectionnez votre modèle sous **Appareils**. Choisissez **Filtres des appareils → Masquer les appareils déconnectés** pour afficher uniquement les modèles détectés. Sélectionnez **Toutes les apps** pour modifier les affectations par défaut ou choisissez le profil d’une app.
2. Cliquez sur une commande physique dans la vue **Schéma** ou sélectionnez une ligne dans la vue **Liste**. L’inspecteur affiche l’affectation et sa description. Sur la ligne **Molette**, cliquez sur **Gauche** ou **Droite**. Vous pouvez aussi choisir **Molette vers la gauche** ou **Molette vers la droite** dans le menu **Commande** de l’inspecteur. Lorsque vous actionnez une commande sur l’appareil, elle apparaît en surbrillance dans les réglages. Le nom de la dernière app active s’affiche sous l’état de la connexion.
3. Choisissez une **Action** et définissez ses options. Pour un **Raccourci clavier**, activez les touches de modification souhaitées et choisissez une touche spéciale dans le menu du clavier. Pour enregistrer toute la combinaison, cliquez sur la touche affichée ou sur **Enregistrer un raccourci…**, puis appuyez sur les touches du raccourci. Pour **Ouvrir une app**, cliquez sur **Choisir…** et sélectionnez une app. Pour supprimer une affectation, sélectionnez **Aucune action**.
4. Placez l’app cible au premier plan et testez la commande. À la première utilisation, **Molette vers la gauche** fait défiler le contenu d’une ligne vers le haut à chaque cran et **Molette vers la droite** le fait défiler vers le bas. Pour un défilement continu, tournez la bague extérieure vers la gauche pour monter ou vers la droite pour descendre. Plus vous éloignez la bague du centre, plus le défilement s’accélère. Ramenez-la vers le centre pour ralentir ou relâchez-la pour arrêter le défilement. Les boutons n’ont aucune affectation initiale.

Choisissez **Aperçu** pour voir les affectations des boutons à côté du schéma de l’appareil. Faites défiler la liste sous le schéma pour consulter les affectations de la molette, de la bague et des combinaisons. Les étiquettes des boutons affichent leur description lorsqu’elle existe. Lorsque vous actionnez une commande sur un Shuttle connecté, elle apparaît en surbrillance et la liste défile jusqu’à la ligne correspondante. Sélectionnez une affectation de la molette, de la bague ou d’une combinaison pour mettre les commandes correspondantes en surbrillance sur le schéma.

Choisissez **Édition → Annuler** ou appuyez sur **⌘Z** pour annuler une modification enregistrée. Choisissez **Édition → Rétablir** ou appuyez sur **⇧⌘Z** pour la rétablir. Shuttle OSS conserve les 100 dernières modifications jusqu’à ce que vous quittiez l’app de réglages. Chaque importation de réglages et chaque enregistrement d’une macro comptent pour une seule modification.

![ShuttleXpress en vue Liste avec un raccourci sélectionné. L’inspecteur affiche la touche, les touches de modification et les options de répétition.](images/xpress-shortcuts.png)

### Configurer la bague {#map-the-shuttle-ring}

Sur la réglette horizontale, cliquez sur une position numérotée pour choisir l’action à exécuter lorsque la bague atteint cette position. Pour les commandes et les actions compatibles, le menu **Répétition** propose une seule exécution, des fréquences de répétition prédéfinies ou un intervalle personnalisé. Pour les raccourcis clavier, vous pouvez aussi maintenir la touche enfoncée jusqu’à ce que vous relâchiez la commande.

L’action associée à **Centre** s’exécute une seule fois lorsque la bague revient au centre, que ce soit par la gauche ou par la droite. Définissez-la dans le profil utilisé par l’app cible pour cet appareil. Placez l’app au premier plan, tournez la bague, puis laissez-la revenir au centre. Pour exécuter une action différente selon le côté, utilisez **Gauche 1 → Centre** ou **Droite 1 → Centre**.

Si vous affectez l’action **Défilement** à une position autre que le centre, choisissez **Répétition → Défilement fluide** pour régler la vitesse de défilement continu avec la bague. Choisissez **Intervalle de la zone de la bague** pour faire défiler le contenu par paliers à l’intervalle par défaut de cette position.

Cliquez sur une flèche entre deux positions pour configurer une transition. La flèche de droite correspond à une rotation vers la droite et celle de gauche à une rotation vers la gauche. Le menu **Commande** propose les sections **Transitions vers la droite** et **Transitions vers la gauche**. Sélectionnez une transition, puis utilisez **Départ** et **Arrivée** pour choisir deux positions distinctes, y compris **Centre**. Une transition entre deux positions non adjacentes se déclenche lorsque l’appareil signale ces deux positions dans deux rapports consécutifs.

![La transition de la position 2 à la position 3 de la bague est sélectionnée sur la réglette. L’inspecteur affiche les sélecteurs Départ et Arrivée.](images/shuttle-transitions.png)

### Créer un profil et passer d’un profil à l’autre {#create-and-switch-profiles}

La barre latérale affiche d’abord **Toutes les apps**, puis regroupe les profils par leur initiale, de A à Z. Les lettres accentuées sont classées avec les lettres sans accent. Les noms qui commencent par un chiffre ou un autre caractère en dehors de la plage A à Z figurent sous **#**.

Cliquez sur **+** à côté de **Profils**. Sélectionnez une app ouverte, cliquez sur **Choisir une app…** ou choisissez **Nouveau profil manuel…**. Sélectionnez **Préréglage vierge** ou **Hériter de « Toutes les apps »**. Un profil associé à une app prend le nom de celle-ci. Pour un profil manuel, saisissez un nom. Si vous optez pour l’héritage, le profil reçoit une copie des affectations actuelles des boutons, de la molette et de la bague, et hérite des combinaisons partagées. Pour créer un autre profil pour la même app, sélectionnez-la à nouveau. Le pilote charge le profil automatique de l’app lorsqu’elle passe au premier plan. Dans la barre des menus, le menu de Shuttle OSS indique le profil actif de chaque appareil connecté.

Pour utiliser un profil manuel, cliquez sur l’icône **Shuttle OSS** dans la barre des menus, ouvrez le sous-menu de l’appareil connecté et choisissez un profil sous **Profils manuels**. Ce profil reste actif quand vous changez d’app. Pour que le profil s’adapte de nouveau à l’app au premier plan, choisissez **Reprendre la sélection automatique** dans le même sous-menu.

Si l’app active dispose de plusieurs profils pour un Shuttle connecté, cliquez sur l’icône **Shuttle OSS** dans la barre des menus, ouvrez le sous-menu de cet appareil et choisissez un profil. Une coche indique le profil actif. Ce choix s’applique à cet appareil pour l’app en cours. La sélection automatique reprend lorsque vous changez d’app.

Faites glisser le séparateur de la barre latérale pour afficher les noms longs. Pour utiliser les affectations d’un profil avec une autre app, faites un clic droit sur ce profil et choisissez **Associer à une app**. Choisissez **Filtres des profils → Masquer les profils des apps absentes** pour masquer les profils des apps que macOS ne trouve pas. Les profils manuels restent visibles.

Maintenez la touche Maj enfoncée pendant que vous cliquez pour sélectionner plusieurs profils consécutifs. Utilisez la touche Commande pour ajouter des profils à la sélection ou en retirer un à un. Appuyez sur **Commande–Suppression** pour supprimer la sélection. Si vous avez sélectionné plusieurs profils, vous pouvez aussi faire un clic droit sur l’une des lignes sélectionnées et choisir **Supprimer les profils sélectionnés**. **Commande–Z** rétablit en une seule fois tous les profils supprimés.

Pour reprendre les affectations d’un profil existant, faites un clic droit dessus et choisissez **Dupliquer le profil**. Si une app possède plusieurs profils, faites un clic droit sur celui à utiliser lorsqu’elle passe au premier plan et choisissez **Définir comme profil automatique par défaut**. Une étoile identifie ce profil. S’il ne contient aucune affectation pour le modèle connecté, le pilote utilise le premier profil de l’app qui en contient pour ce modèle.

Affectez l’action **Changer de profil** à une commande. Choisissez ensuite le profil suivant ou précédent de l’app active, un profil précis ou **Sélection automatique** pour revenir au profil automatique par défaut. Le changement s’applique à l’appareil qui l’a déclenché et reste en vigueur jusqu’à ce qu’une autre app passe au premier plan. Pour parcourir les profils à l’aide d’un seul bouton, affectez **Changer de profil → Suivant pour l’app active** à ce même bouton dans chacun des profils.

Dans **Réglages du pilote… → Changement de profil**, activez **Afficher le changement de profil en surimpression** pour voir brièvement le nouveau profil quand vous en changez dans la même app. L’indication disparaît automatiquement et ne figure pas dans le centre de notifications.

### Combiner les commandes de l’appareil {#combine-device-controls}

Sélectionnez **Toutes les apps** ou un profil, choisissez votre modèle de Shuttle, puis ouvrez **Combinaisons…** dans l’inspecteur des affectations. Le schéma affiche les boutons **1 à 5** du ShuttleXpress, **1 à 13** du ShuttlePRO v1 ou **1 à 15** du ShuttlePRO v2. Sélectionnez des boutons d’un même appareil et, si vous le souhaitez, une seule commande de la molette ou de la bague. Affectez ensuite un raccourci, une macro ou une autre action à cette combinaison. Chaque profil peut hériter des combinaisons de **Toutes les apps**, les remplacer ou les désactiver.

| Modèle | Boutons seuls | Boutons avec molette ou bague | Total des combinaisons configurables |
| --- | ---: | ---: | ---: |
| ShuttleXpress | 26 | 7 037 | **7 063** |
| ShuttlePRO v1 | 8 178 | 1 859 357 | **1 867 535** |
| ShuttlePRO v2 | 32 752 | 7 438 109 | **7 470 861** |

La colonne « Boutons seuls » compte une seule fois chaque groupe d’au moins deux boutons, quel que soit l’ordre dans lequel vous appuyez dessus. Vous pouvez aussi associer un ou plusieurs boutons à l’une des 227 commandes de la molette et de la bague. Ces commandes comprennent les deux sens de rotation de la molette, les 15 zones de la bague, centre compris, et 210 transitions tenant compte du sens de rotation. Chaque transition part de l’une des 15 positions pour rejoindre l’une des 14 autres. Les totaux indiquent le nombre de combinaisons que vous pouvez configurer dans les réglages. Les combinaisons que vous pouvez effectivement déclencher dépendent des commandes simultanées que votre Shuttle sait détecter et transmettre.

Pour les exemples avec la molette ou la bague, maintenez le **bouton 1** du ShuttleXpress, le **bouton 10** du ShuttlePRO v1 ou le **bouton 14** du ShuttlePRO v2 enfoncé avec le pouce. Tournez la molette ou la bague avec l’index ou le majeur. Dans le profil de l’app concernée, choisissez **Raccourci clavier** pour chaque action.

| Combinaison | Exemple à une main |
| --- | --- |
| Au moins deux boutons | Dans Premiere Pro, appuyez sur les deux boutons voisins **Bouton 1 + Bouton 2** pour ajouter une marque (`M`). L’ordre d’appui n’a pas d’importance. |
| Un ou plusieurs boutons maintenus enfoncés et rotation de la molette | Dans Lightroom Classic, maintenez le bouton sous le pouce et tournez la molette vers la gauche pour passer à la photo précédente du film fixe (`Flèche gauche`) ou vers la droite pour passer à la suivante (`Flèche droite`). Enregistrez une combinaison par sens de rotation. |
| Un ou plusieurs boutons maintenus enfoncés et zone de la bague | Dans Lightroom Classic, affectez `Flèche droite` à la combinaison du bouton sous le pouce et de la position **Droite 1**. Réglez **Répétition** sur **5 par seconde**. Maintenez le bouton enfoncé et la bague en position pour parcourir le film fixe. Pour arrêter, sortez la bague de cette zone ou relevez le pouce. |
| Un ou plusieurs boutons maintenus enfoncés et transition de la bague dans un sens donné | Dans Premiere Pro, associez le bouton sous le pouce à la transition **Centre → Droite 1** pour lancer la lecture avant (`L`) et à **Droite 1 → Centre** pour l’arrêter (`K`). Maintenez le bouton enfoncé pendant que vous laissez la bague revenir au centre. |

Adobe répertorie ses raccourcis par défaut dans la [liste des raccourcis de Premiere Pro](https://helpx.adobe.com/premiere/desktop/get-started/keyboard-shortcuts/default-keyboard-shortcuts.html), le [guide de lecture de Premiere Pro](https://helpx.adobe.com/premiere/desktop/render-and-export/render-sequences-for-playback/play-active-sequence-in-program-monitor.html) et la [liste des raccourcis de Lightroom Classic](https://helpx.adobe.com/lightroom-classic/desktop/introduction-to-lightroom-classic/keyboard-shortcuts.html).

Dans un profil After Effects, reprenez le même geste avec le pouce et la molette. Affectez `Page précédente` à la rotation vers la gauche et `Page suivante` à la rotation vers la droite pour vous déplacer image par image. [Guide Adobe sur la prévisualisation dans After Effects](https://helpx.adobe.com/after-effects/desktop/view-and-preview/preview-video-and-audio/previewing.html)

Pour enregistrer une combinaison depuis un appareil connecté, choisissez **Enregistrer une combinaison…**. Maintenez les boutons enfoncés ensemble, puis relâchez-en un ou tournez la molette sans les relâcher. Pour la bague, réglez **Enregistrer la bague comme** sur **Zone de la bague** ou **Transition de la bague**. Tournez la bague en maintenant les boutons enfoncés, puis relâchez un bouton à la position d’arrivée. Vous pouvez ajuster votre sélection sur le schéma ou à l’aide des sélecteurs de position.

Les boutons enfoncés doivent correspondre exactement à ceux de la combinaison enregistrée. Si vous maintenez un bouton de plus, vous devez configurer une affectation distincte pour l’ensemble des boutons. La combinaison reconnue est prioritaire sur l’action de chaque commande prise isolément. Lorsqu’un bouton fait partie d’une combinaison, son action individuelle ne se déclenche qu’au relâchement. Même si vous avez configuré un appui prolongé ou une répétition, le pilote ne transmet qu’un seul appui.

Si la bague franchit plusieurs positions entre deux rapports de l’appareil, le pilote recherche une transition correspondant aux positions de départ et d’arrivée signalées. S’il ne trouve pas de correspondance directe, il vérifie dans l’ordre chaque transition entre positions voisines. Une combinaison avec transition peut s’exécuter en même temps qu’une action distincte affectée à la zone d’arrivée. Pour transférer vos combinaisons sur un autre Mac, enregistrez une **Sauvegarde Shuttle OSS**.

### Utiliser des macros {#use-macros}

Ouvrez **Macros…** pour consulter les macros importées ou cliquez sur **+** pour en créer une. Cliquez sur **Ajouter** pour insérer une étape dans la séquence et réglez le délai avant son exécution si nécessaire. Si vous ajoutez plusieurs groupes, chaque activation exécute le groupe suivant, puis le cycle reprend au premier groupe. Cliquez sur **Terminé**, choisissez **Exécuter une macro** pour la commande souhaitée et sélectionnez la macro.

Si un appareil se déconnecte, rebranchez-le. Si l’app signale une erreur d’ouverture du périphérique USB, fermez les autres logiciels qui utilisent cet appareil et cliquez sur **Reconnecter les appareils**.

### Utiliser les commandes système {#use-system-controls}

Dans **Commande système → Fenêtres et bureau**, choisissez **Passer à l’espace de gauche** ou **Passer à l’espace de droite**. Ces actions utilisent les raccourcis Contrôle–Flèche gauche et Contrôle–Flèche droite. Si nécessaire, activez **Aller à l’espace de gauche** et **Aller à l’espace de droite** dans **Réglages Système → Clavier → Raccourcis clavier → Mission Control**. [Guide Apple sur les espaces](https://support.apple.com/en-sg/guide/mac-help/-mh14112/mac)

Les options de **Mosaïque de fenêtres** permettent d’agrandir une fenêtre pour remplir le bureau, de la centrer, de la placer en mosaïque, de réorganiser les fenêtres ou de rétablir leur taille. La rubrique **Outils système** donne accès à Spotlight, au centre de contrôle et aux captures d’écran. **Accessibilité** permet notamment de déplacer le point de sélection au clavier et de changer de source d’entrée. Les actions qui reposent sur des raccourcis utilisent les combinaisons standard de macOS. [Raccourcis clavier Apple](https://support.apple.com/en-us/102650)

**Changer d’utilisateur** ouvre l’écran de sélection d’un utilisateur de macOS, lorsqu’il est disponible, et laisse votre session ouverte.

Les actions **Fermer la session…**, **Redémarrer…** et **Éteindre…** affichent les zones de dialogue de confirmation de macOS. La première fois que le pilote demande un redémarrage ou une extinction, macOS peut également demander une autorisation d’automatisation. **Réglages du mode d’énergie…** ouvre les réglages Batterie ou Énergie, où vous pouvez choisir l’un des modes pris en charge par votre Mac. [Guide Apple sur les modes d’énergie](https://support.apple.com/en-us/101613)

## Préparer un brouillon avec Apple Intelligence {#draft-with-apple-intelligence}

Sur un Mac avec puce Apple sous macOS 26 ou version ultérieure, activez Apple Intelligence dans Réglages Système. Shuttle OSS utilise le modèle intégré au Mac pour préparer des brouillons de préréglages. [Configuration requise pour Apple Intelligence](https://support.apple.com/en-us/121115)

1. Sélectionnez un profil et ouvrez **Aperçu**. Cliquez sur le bouton en forme d’étincelles pour afficher la barre latérale Agents et Apple Intelligence. Vous pouvez aussi l’ouvrir via **Fichiers de réglages → Agents et Apple Intelligence…**.
2. Dans **Modèles de Shuttle**, sélectionnez un ou plusieurs appareils. Le modèle affiché dans l’aperçu est présélectionné. Conservez le profil sélectionné ou choisissez **Nouveau profil**, puis réglez **Point de départ** sur **Préréglage vierge** ou **Hériter de « Toutes les apps »**. Cliquez sur **Choisir une app…** pour associer le nouveau préréglage à une app et lui donner son nom, ou saisissez un nom pour créer un profil manuel.
3. Décrivez les modifications et cliquez sur **Envoyer**. Si la conversation est vide, vous pouvez sélectionner un exemple pour remplir le champ du message, puis le modifier avant l’envoi. Vous pouvez aussi cliquer sur une commande dans l’aperçu et y faire référence dans votre demande. Indiquez le nom de la commande de l’app, par exemple « Afficher la barre du chemin d’accès » dans le Finder, ou précisez les touches souhaitées.
4. Suivez l’activité de l’assistant pendant qu’il vérifie les raccourcis demandés et prépare le brouillon. Développez **Étapes de création du brouillon** au-dessus d’une réponse pour consulter le détail des opérations. Affinez le brouillon dans la même conversation. Pour ne modifier qu’un seul modèle, précisez son nom dans votre réponse.
5. Passez d’un modèle à l’autre dans la barre latérale principale pour examiner les affectations proposées. Choisissez **Appliquer le brouillon** pour enregistrer toutes les modifications en une seule fois ou **Abandonner le brouillon** pour revenir aux affectations enregistrées. Choisissez **Recommencer** pour sélectionner d’autres modèles.

Si vous demandez la même affectation pour plusieurs modèles, l’assistant utilise les positions correspondantes autour de la molette. Par exemple, le bouton latéral gauche porte le numéro 1 sur le ShuttleXpress, le numéro 5 sur le ShuttlePRO v1 et le numéro 14 sur le ShuttlePRO v2. Si vous préférez un autre emplacement, indiquez le nom de chaque modèle et le numéro du bouton correspondant.

Pour rechercher un raccourci, l’assistant consulte les menus de l’app sélectionnée si elle est ouverte et que le pilote a accès aux fonctionnalités d’accessibilité. Il peut aussi consulter l’aide intégrée de l’app. L’aperçu indique la source à côté de l’affectation proposée. Si plusieurs raccourcis correspondent, précisez la commande ou le contexte souhaité.

La question « Quels raccourcis propose cette application ? » permet de consulter les commandes vérifiées avant de préparer le brouillon. Vous pouvez ensuite indiquer le nom d’une commande ou le numéro de l’option, par exemple « Option 2 sur le bouton 3 ». Shuttle OSS vérifie à nouveau le raccourci avant de préparer le brouillon. Pour modifier une commande sélectionnée tout en conservant sa description, demandez « Mets F7 à la place sur le bouton sélectionné. Garde la description. »

Si vous connaissez déjà les touches, indiquez directement la commande et le raccourci, par exemple « Mets Commande+K sur le bouton 3 ». L’assistant crée alors l’affectation sans rechercher le raccourci dans l’app. Lorsque vous copiez, déplacez ou permutez des affectations, l’action, la note et les réglages de répétition compatibles sont conservés. Par exemple, « Échange les boutons 2 et 4 » permute les affectations du brouillon en cours. Si la commande ou l’action est ambiguë, l’assistant vous demande une précision avant de proposer une modification.

<a name="agent-edit-setup"></a>

## Appliquer les modifications de préréglages approuvées {#apply-approved-preset-edits}

La commande `shuttle-oss-agent` fournie avec Shuttle OSS permet de copier ou de renommer des préréglages enregistrés et de modifier les affectations des boutons, de la molette, de la bague et des combinaisons. Vous pouvez vérifier et approuver un ensemble de modifications dans un client compatible avec le protocole ACP (Agent Client Protocol) ou le préparer et l’appliquer à l’aide de la commande locale.

Pour créer des brouillons via ACP, activez Apple Intelligence sur un Mac compatible doté d’une puce Apple et équipé de macOS 26 ou version ultérieure. La commande locale accepte les lots de modifications au format JSON à partir de macOS 15. Les exemples supposent que vous avez installé Shuttle OSS dans `/Applications`. Si vous l’avez installé ailleurs, indiquez le chemin complet de `Contents/MacOS/shuttle-oss-agent` dans l’app installée. [Configuration requise pour Apple Intelligence](https://support.apple.com/en-us/121115)

Choisissez votre client. [JetBrains AI Chat](#agent-jetbrains) · [Zed](#agent-zed) · [Codex ou Claude Code en local](#agent-local-command)

### JetBrains AI Chat {#agent-jetbrains}

1. Dans la fenêtre **AI Chat**, ouvrez le menu des agents et choisissez **Add Custom Agent**. Le fichier `~/.jetbrains/acp.json` s’ouvre. [Configurer un agent personnalisé dans JetBrains](https://www.jetbrains.com/help/ai-assistant/acp.html#add-a-custom-agent)
2. Si le fichier est vide, collez-y la configuration ci-dessous. S’il contient déjà une configuration, ajoutez l’entrée **Shuttle OSS** dans `agent_servers` ou, si cet objet n’existe pas, ajoutez-le en entier.

    ```json
    {
      "agent_servers": {
        "Shuttle OSS": {
          "command": "/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-agent",
          "args": ["acp"]
        }
      }
    }
    ```

3. Enregistrez le fichier, sélectionnez **Shuttle OSS** dans AI Chat et envoyez une demande de modification. Suivez ensuite les étapes de vérification ci-dessous.

### Zed {#agent-zed}

1. Dans un projet local, choisissez **Agent Settings → External Agents → Add Agent → Add Custom Agent**. Zed ouvre le fichier de réglages. [Configurer un agent personnalisé dans Zed](https://zed.dev/docs/ai/external-agents#custom-agents)
2. Dans `agent_servers`, remplacez l’entrée d’exemple par celle de **Shuttle OSS** en reprenant les champs ci-dessous. Conservez les autres réglages et enregistrez le fichier.

    ```json
    {
      "agent_servers": {
        "Shuttle OSS": {
          "type": "custom",
          "command": "/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-agent",
          "args": ["acp"]
        }
      }
    }
    ```

3. Dans le panneau **Agent Panel**, utilisez le sélecteur d’agents pour démarrer une conversation avec **Shuttle OSS**. Suivez ensuite les étapes de vérification ci-dessous.

### Vérifier et approuver les modifications via ACP {#agent-review}

1. Indiquez le nom d’un préréglage existant et décrivez la modification souhaitée. Par exemple, pour affecter Commande–L au bouton 14 du Pro v2 dans votre préréglage Firefox et lui donner un libellé, demandez « In my Firefox preset, set Pro v2 Button 14 to Command+L and label it Focus Address Bar. » Pour modifier plusieurs appareils, précisez les modèles ou demandez à utiliser la commande équivalente sur tous les modèles.
2. Suivez la progression dans le client pendant que Shuttle OSS prépare et vérifie les modifications. Pour chaque ligne, comparez les valeurs avant et après modification et vérifiez le profil et l’appareil concernés.
3. Si tout est correct, choisissez **Appliquer une fois**. Les réglages d’autorisation de votre client s’appliquent. Si les réglages concernés ont changé pendant votre vérification, examinez la liste mise à jour avant de donner à nouveau votre accord. [Demandes d’autorisation ACP](https://agentclientprotocol.com/protocol/v1/tool-calls#requesting-permission)

Pour créer une variante de votre préréglage calibre qui facilite la navigation dans la bibliothèque et la lecture des livres, demandez « Make a copy of my calibre preset for library and book browsing. » L’agent recherche les préréglages et les raccourcis de la même façon que les outils MCP. Vérifiez le nouveau profil et les affectations proposées. La copie reste associée à la même app que l’original. Vous conservez le préréglage d’origine et toutes ses affectations.

### Utiliser Codex ou Claude Code en local {#agent-local-command}

1. Démarrez une session locale sur le Mac où Shuttle OSS est installé. Dans l’app de bureau ChatGPT, choisissez **Codex** puis **Local**. Dans Claude Desktop, ouvrez l’onglet **Code** et choisissez un environnement **Local**. Vous pouvez aussi utiliser leurs clients en ligne de commande. [Environnements Codex](https://learn.chatgpt.com/docs/environments/modes) · [Environnements de bureau Claude Code](https://code.claude.com/docs/en/desktop#environment-configuration)
2. Retrouvez l’identifiant du préréglage existant avec l’outil MCP `list_presets`. Vous pouvez aussi exporter le profil actuel au format **Sauvegarde Shuttle OSS** et consulter son champ `id` dans `mappings.profiles`. Demandez à l’assistant d’enregistrer les modifications souhaitées dans `changes.json`. Remplacez l’identifiant de l’exemple par celui de votre préréglage.

    ```json
    {
      "version": 1,
      "operations": [
        {
          "kind": "renameProfile",
          "profileID": "org.mozilla.firefox",
          "name": "Firefox Browser"
        },
        {
          "kind": "binding",
          "profileID": "org.mozilla.firefox",
          "model": "proV2",
          "trigger": "button-14",
          "action": "shortcut",
          "value": "Command+L",
          "note": "Focus Address Bar"
        }
      ]
    }
    ```

    Ajoutez une opération d’affectation par appareil en précisant le modèle `express`, `proV1` ou `proV2`. La commande `jog-left` correspond à une rotation de la molette vers la gauche. Pour la combinaison `14|jog-right`, maintenez le bouton 14 enfoncé et tournez la molette vers la droite. Pour les opérations `copy`, `move` et `swap`, indiquez l’identifiant de la commande source dans `value` et celui de la commande de destination dans `trigger`.

    Pour dupliquer un préréglage, utilisez `"kind": "duplicateProfile"`. Renseignez `profileID` avec l’identifiant du profil d’origine, `name` avec le nom de la copie et `newProfileID` avec un nouvel UUID sous forme de chaîne de caractères. Pour modifier les affectations de la copie dans le même lot, utilisez cet UUID comme valeur de `profileID`.

3. Demandez à l’assistant d’exécuter la commande suivante et d’afficher le récapitulatif. Le résultat JSON contient l’identifiant `id` du récapitulatif et les valeurs avant et après chaque modification.

    ```sh
    '/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-agent' prepare changes.json
    ```

4. Si le récapitulatif est correct, demandez à l’assistant d’exécuter `apply` avec l’identifiant `id` obtenu. Les autorisations d’exécution de la session locale s’appliquent. Pour abandonner les modifications, exécutez `discard` avec le même identifiant. Si les réglages ont changé ou si le lot n’est plus en attente, relancez `prepare` et vérifiez le nouveau récapitulatif.

    ```sh
    '/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-agent' apply 'REVIEW-ID'
    ```

### Annuler un lot de modifications {#agent-undo}

Ouvrez les réglages de Shuttle OSS et choisissez **Édition → Annuler « Modifications de préréglages approuvées »**. Cette commande apparaît lorsque le lot est la prochaine opération que vous pouvez annuler. Vous pouvez annuler toutes les modifications du lot en une seule fois, même après avoir redémarré Shuttle OSS. En cas de conflit avec une modification ultérieure, Shuttle OSS interrompt l’annulation avant de modifier le moindre réglage.

## Importer et exporter des configurations {#import-and-export-configurations}

| Format | Extension de fichier | Utilisation |
| :-------------------- | :------------------ | :----------------------------------------- |
| Sauvegarde Shuttle OSS | `.contourshuttle` | Sauvegarder ou transférer les affectations et les macros de cette app. |
| Contour Shuttle (v4) | `.shuttleSettings` | Échanger des réglages avec l’ancienne app officielle. |
| Contour Design Multimedia (v5) | `.contourmmcfgm` | Échanger des réglages avec l’app officielle actuelle. |

Vous pouvez importer et exporter les profils du ShuttlePRO v1 au format de sauvegarde natif ou au format Contour Shuttle v4. L’exportation au format v5 ignore les affectations du ShuttlePRO v1. L’importation des affectations propres à ce modèle depuis les fichiers de l’app officielle v5 reste à vérifier.

### Exporter ou sauvegarder des configurations {#export-or-back-up-configurations}

1. Dans les réglages de Shuttle OSS, ouvrez **Fichiers de réglages** dans la barre latérale.
2. Choisissez **Exporter tous les réglages** pour inclure tous les profils, les affectations par défaut et les macros. Pour partager un seul profil, sélectionnez-le dans la barre latérale et choisissez **Exporter le profil actuel**. Le fichier exporté contient également les macros utilisées par ce profil.
3. Choisissez le format et l’emplacement du fichier. Le format **Sauvegarde Shuttle OSS** conserve toutes les affectations de l’app. Les formats Contour v4 et v5 peuvent omettre des affectations ou des options qu’ils ne prennent pas en charge. Par exemple, le format v4 ne peut pas enregistrer les transitions entre deux positions non adjacentes de la bague. Vérifiez les éventuelles omissions signalées après l’exportation.

### Importer les réglages du pilote officiel {#import-from-the-official-driver}

Dans **Contour Shuttle** (v4), choisissez **Export Settings…** ou **Export All Settings…** dans **Settings Management Tools**. [Manuel de Contour v4](https://www.bhphotovideo.com/lit_files/616191.pdf#page=6)

Dans l’app officielle actuelle, **Contour Design Multimedia** (v5), exportez une configuration au format `.contourmmcfgm`. Le mode de défilement à la molette de la v4 et les zones de défilement continu de la v5 sont importés en mode **Défilement fluide**.

1. Dans le Finder, ouvrez le fichier avec Shuttle OSS pour afficher un aperçu de l’importation. Si le Finder utilise une autre app pour cette extension, choisissez **Ouvrir avec → Shuttle OSS**. Vous pouvez aussi sélectionner le fichier dans **Fichiers de réglages → Importer des réglages**. L’aperçu indique le format détecté.
2. Choisissez **Tout importer** pour importer l’intégralité du fichier. Pour n’importer que certains profils, cochez-les et cliquez sur **Importer la sélection**. Les macros utilisées par ces profils sont incluses. Cochez **Inclure les affectations de « Toutes les apps »** pour importer également les affectations par défaut du fichier.
3. Si le message **Remplacer les réglages existants ?** s’affiche, vérifiez les affectations ou les macros qui seront remplacées sur les appareils concernés, ainsi que les changements d’app associée à un profil. Choisissez **Importer** ou **Annuler**. L’importation fusionne les réglages pris en charge et conserve les autres profils.
4. Consultez le bilan de l’importation. Vérifiez les actions signalées comme ignorées ou simplifiées et testez les profils importés dans les apps correspondantes. Si une action **Ouvrir une app** fait référence à un chemin différent de celui de votre Mac, sélectionnez l’app installée sur votre Mac dans l’affectation correspondante.

Si vous préférez le profil v4 d’une app, importez d’abord le fichier d’exportation complet de la v5, puis le profil v4. Sauvegardez au format natif toutes les affectations que vous souhaitez conserver.

![Aperçu de l’importation de réglages Contour Design Multimedia avec deux profils sélectionnés.](images/import-profiles.png)

### Importer un préréglage Ulanzi Studio {#import-a-ulanzi-studio-preset}

1. Exportez un préréglage D100H ne comportant qu’une seule disposition au format `.ulanziDeckProfile` ou `.zip`. [Instructions d’exportation des préréglages Ulanzi Studio](https://bbs.ulanzistudio.com/thread-159-1-1.html)
2. Dans Shuttle OSS, choisissez **Fichiers de réglages → Importer des réglages → Préréglage Ulanzi Studio…**. Sélectionnez un modèle de Shuttle et cliquez sur l’un des deux schémas ou sur une ligne d’affectation pour afficher à la fois la source et la destination. Vérifiez les actions ignorées avant d’importer le préréglage. Pour associer le profil à une app, choisissez d’abord **Profil manuel → Choisir une app…**.
3. Choisissez **Importer le profil**. Le profil du modèle sélectionné et les macros qu’il utilise sont ajoutés en une seule opération que vous pouvez annuler.

Les actions des trois boutons du haut du D100H sont réparties entre les boutons du haut du Shuttle. Sur le ShuttleXpress, les boutons extérieurs reprennent les actions des boutons latéraux inférieurs du D100H ou, à défaut, celles des boutons supérieurs du même côté. Si les deux boutons d’un côté ont une action, sélectionnez celle à conserver dans l’aperçu. Le bouton central peut reprendre l’action **Clic sur la molette** si le bouton du milieu de la rangée supérieure du D100H n’a pas d’affectation. Les ShuttlePRO v1 et v2 disposent de boutons pour les deux paires latérales. L’action **Clic sur la molette** est alors affectée à un bouton situé juste au-dessus de la molette.

**Tourner vers la gauche** et **Tourner vers la droite** correspondent respectivement à **Molette vers la gauche** et **Molette vers la droite** sur la molette intérieure. **Appuyer et tourner vers la gauche** se déclenche une fois lorsque la bague extérieure passe de **Centre** à **Gauche 1**. Il en va de même pour **Appuyer et tourner vers la droite** de **Centre** à **Droite 1**. L’aperçu signale les actions qui n’ont pas d’équivalent, notamment les appuis doubles ou prolongés sur les boutons du D100H, les gestes associant un bouton à une rotation et les actions de modules externes non prises en charge. Si votre clavier n’utilise pas la disposition américaine, vérifiez les raccourcis qui font appel à des touches de caractères.

<a name="mcp-setup"></a>

## Connecter un client MCP {#connect-an-mcp-harness}

Shuttle OSS inclut le serveur MCP et la compétence `shuttle-presets` pour les agents. Le serveur s’exécute sur le Mac où vous avez démarré la session locale de l’assistant. L’app installée contient tout le nécessaire pour lancer le serveur.

Pour utiliser l’outil `lookup_app_shortcuts`, indiquez la commande recherchée ainsi que l’identifiant du préréglage (champ `profile_id` renvoyé par `list_presets`) ou l’identifiant de lot de l’app (`bundle_id`). L’outil renvoie les champs des raccourcis au format natif et indique leurs sources. Par exemple, envoyez `{"bundle_id":"com.adobe.AfterEffects.application","query":"Split Layer"}`.

Utilisez `search_app_shortcuts` pour trouver les commandes utiles à une tâche. Indiquez l’identifiant du préréglage ou de l’app et un à huit termes de recherche dans `terms`. Par exemple, envoyez `{"bundle_id":"net.kovidgoyal.calibre","terms":["view","book details","cover grid"]}` pour trouver les commandes de navigation et les sources des raccourcis correspondants.

Les deux outils consultent les menus de l’app en cours d’exécution et son aide intégrée. Le champ `documentation_urls` répertorie les adresses de l’aide, de la documentation, de l’assistance ou du site web fournies par l’app installée, même si aucun raccourci ne correspond à la recherche sur votre Mac. Pour trouver le guide des raccourcis de l’éditeur, le client peut ouvrir ces liens ou utiliser ses propres outils de recherche.

La section `edit_proposal` de `describe_preset_schema` décrit le format JSON accepté par la commande locale. Elle contient un exemple de duplication d’un préréglage et de modification d’une affectation dans la copie. Préparez la proposition et vérifiez les modifications avant de les appliquer. [Configurer la commande locale](#agent-local-command)

Lorsque vous créez un préréglage, la compétence intégrée vous invite à choisir un point de départ si vous ne l’avez pas déjà précisé. L’outil `get_preset_starting_point` renvoie les affectations initiales au format natif pour `blank` ou `all_applications`.

1. Dans Shuttle OSS, choisissez **Aide → Copier la configuration MCP**. Pour consulter la valeur de `command`, collez la configuration dans un document en texte brut. Les exemples ci-dessous supposent que vous avez installé l’app dans `/Applications`. Si elle se trouve ailleurs, utilisez le chemin copié. Si vous déplacez l’app, mettez à jour la configuration du client.
2. Choisissez **Aide → Afficher la compétence de gestion des préréglages dans le Finder**. Lorsqu’une étape vous demande de copier la compétence, copiez l’intégralité du dossier `shuttle-presets`, y compris le fichier `SKILL.md` et le dossier `references`. Dans le Finder, choisissez **Aller → Aller au dossier…** (Maj–Commande–G) pour ouvrir un dossier dont le chemin commence par `~`.

Choisissez votre client. [Claude Desktop](#mcp-claude-desktop) · [Claude Code](#mcp-claude-code) · [Codex](#mcp-codex) · [VS Code avec GitHub Copilot](#mcp-copilot) · [Grok Build (Cursor)](#mcp-cursor)

### Claude Desktop {#mcp-claude-desktop}

1. Ouvrez Claude Desktop. Si votre version propose **Settings → Developer → Edit Config**, choisissez cette commande pour ouvrir le fichier de configuration. Vous pouvez aussi l’ouvrir dans TextEdit en exécutant les commandes suivantes dans l’app Terminal de macOS.

    ```sh
    mkdir -p "$HOME/Library/Application Support/Claude"
    touch "$HOME/Library/Application Support/Claude/claude_desktop_config.json"
    open -e "$HOME/Library/Application Support/Claude/claude_desktop_config.json"
    ```

2. Si le fichier est vide ou ne contient que `{}`, collez-y tout le code JSON copié depuis Shuttle OSS. S’il contient déjà un objet `mcpServers`, ajoutez-y l’entrée `shuttle-oss`. S’il ne contient que d’autres réglages, ajoutez l’objet `mcpServers` copié en conservant ces réglages.
3. Enregistrez le fichier, quittez Claude Desktop avec Commande–Q, puis rouvrez l’app. Dans une nouvelle conversation, ouvrez **+ → Connectors** et recherchez `shuttle-oss`. [Vérifier la connexion dans Claude Desktop](https://support.claude.com/en/articles/10949351-getting-started-with-local-mcp-servers-on-claude-desktop) · [Fichier de configuration local](https://modelcontextprotocol.io/docs/develop/connect-local-servers)
4. Dans le Finder, copiez le dossier de la compétence dans Téléchargements. Faites un clic droit sur la copie et choisissez **Compresser « shuttle-presets »**. Dans Claude, choisissez **Customize → Skills → + → Create skill → Upload a skill**. Importez le fichier ZIP et activez la compétence. Si **Skills** n’apparaît pas, vérifiez que l’exécution de code et la création de fichiers sont activées dans **Settings → Capabilities**. [Installer une compétence dans Claude](https://support.claude.com/en/articles/12512180-use-skills-in-claude)

### Claude Code {#mcp-claude-code}

1. Dans Terminal, enregistrez le serveur et créez votre dossier personnel de compétences.

    ```sh
    claude mcp add --transport stdio --scope user shuttle-oss -- \
      '/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-mcp'
    mkdir -p ~/.claude/skills
    ```

2. Dans le Finder, copiez le dossier de la compétence dans `~/.claude/skills/`. Ouvrez une nouvelle session locale de Claude Code. Exécutez `/mcp` pour vérifier que `shuttle-oss` est connecté, puis commencez votre demande de préréglage par `/shuttle-presets`. [Configurer MCP dans Claude Code](https://code.claude.com/docs/en/mcp) · [Emplacement des compétences dans Claude Code](https://code.claude.com/docs/en/skills)

### Codex {#mcp-codex}

1. Dans l’app de bureau ChatGPT, ouvrez **Settings → MCP servers → Add server**. Saisissez le nom `shuttle-oss`, choisissez **STDIO** et collez le chemin de l’exécutable indiqué par `command` dans le champ de commande. Laissez le champ des arguments vide. Enregistrez et choisissez **Restart**. Si vous utilisez Codex CLI, enregistrez le serveur en exécutant la commande suivante dans Terminal. [Configurer MCP dans Codex](https://learn.chatgpt.com/docs/extend/mcp?surface=cli)

    ```sh
    codex mcp add shuttle-oss -- \
      '/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-mcp'
    ```

2. Si nécessaire, exécutez `mkdir -p ~/.agents/skills` dans Terminal. Dans le Finder, copiez le dossier de la compétence dans `~/.agents/skills/`.
3. Ouvrez une nouvelle session locale de Codex et vérifiez la connexion avec `/mcp`. Pour sélectionner `shuttle-presets`, saisissez `@` dans le champ de rédaction de l’app de bureau ou `$` dans l’interface en ligne de commande. [Emplacement et utilisation des compétences dans Codex](https://learn.chatgpt.com/docs/build-skills)

### VS Code avec GitHub Copilot {#mcp-copilot}

1. Connectez-vous à GitHub Copilot, ouvrez un dossier local dans VS Code et sélectionnez **Copilot** dans le menu **Session Target** de la vue **Chat**. Vous pouvez créer un dossier vide pour travailler sur les préréglages.
2. Ouvrez la palette de commandes (Maj–Commande–P) et exécutez **MCP: Add Server**. Choisissez **Command (stdio)** et saisissez le chemin de l’exécutable entre guillemets droits pour que les espaces soient pris en compte.

    ```text
    "/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-mcp"
    ```

3. Saisissez `shuttle-oss` comme identifiant du serveur. Choisissez **Global → Copilot Global**. Lisez la demande de confirmation et autorisez le serveur si la commande Shuttle OSS affichée correspond à celle que vous avez saisie. [Configurer MCP dans VS Code](https://code.visualstudio.com/docs/agent-customization/mcp-servers#add-a-server-by-url-or-command)
4. Si nécessaire, exécutez `mkdir -p ~/.copilot/skills` dans Terminal. Dans le Finder, copiez le dossier de la compétence dans `~/.copilot/skills/`. Ouvrez une nouvelle conversation avec Copilot et sélectionnez `/shuttle-presets` pour votre demande de préréglage. [Configurer les compétences dans Copilot](https://code.visualstudio.com/docs/agent-customization/agent-skills)

### Grok Build (anciennement Cursor) {#mcp-cursor}

1. Dans Terminal, exécutez les commandes suivantes pour ouvrir le fichier de configuration global de MCP dans TextEdit.

    ```sh
    mkdir -p ~/.cursor/skills
    touch ~/.cursor/mcp.json
    open -e ~/.cursor/mcp.json
    ```

2. Si le fichier est vide, collez-y le code JSON ci-dessous. S’il contient déjà un objet `mcpServers`, ajoutez-y l’entrée `shuttle-oss`. Utilisez le chemin de la commande copié depuis Shuttle OSS et enregistrez le fichier.

    ```json
    {
      "mcpServers": {
        "shuttle-oss": {
          "type": "stdio",
          "command": "/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-mcp"
        }
      }
    }
    ```

3. Dans le Finder, copiez le dossier de la compétence dans `~/.cursor/skills/`. Quittez et rouvrez Grok Build, puis vérifiez que `shuttle-oss` est activé sous **Customize**. Démarrez une conversation locale en mode **Agent** et saisissez `/` pour sélectionner `shuttle-presets`. [Configurer MCP dans Grok Build](https://docs.grok.com/build/agents-window/mcp) · [Configurer les compétences dans Grok Build](https://docs.grok.com/build/agents-window/skills)

### Tester la connexion et créer un préréglage {#mcp-try-a-preset}

1. Demandez à votre assistant « Utilise les outils de Shuttle OSS pour dresser la liste de mes préréglages enregistrés et m’indiquer les combinaisons que je peux affecter à la molette ou à la bague du ShuttlePRO v2. » Vérifiez qu’il appelle `list_presets` et `describe_preset_schema`.
2. Essayez une demande précise, comme « Crée un préréglage ShuttlePRO v2 pour Affinity. Utilise la bague pour le défilement vertical. Quand je maintiens le bouton 14 enfoncé, utilise-la pour le défilement horizontal. Enregistre le préréglage dans un fichier `.contourshuttle`. »
3. Enregistrez ou téléchargez le fichier sur votre Mac. Sélectionnez-le dans le Finder et appuyez sur Option–Commande–C pour copier son chemin absolu. Transmettez ce chemin à l’assistant et demandez-lui d’exécuter `validate_backup` et `preview_import`.
4. Vérifiez l’aperçu. Pour appliquer le préréglage, choisissez **Fichiers de réglages → Importer des réglages → Sauvegarde Shuttle OSS…** dans Shuttle OSS.

Si vous utilisez un autre client local, ajoutez un serveur stdio nommé `shuttle-oss` en indiquant le chemin de la commande copiée. Laissez le champ des arguments vide. Utilisez le gestionnaire de compétences du client ou fournissez-lui les deux fichiers Markdown inclus en guise d’instructions.

## Désinstaller Shuttle OSS {#uninstall}

1. Pour conserver vos affectations et vos macros, choisissez **Fichiers de réglages → Exporter tous les réglages → Sauvegarde Shuttle OSS…** et enregistrez le fichier dans un autre emplacement.
2. Ouvrez **Réglages du pilote…** et désactivez **Lancer à l’ouverture de session** si cette option est activée. Si une ancienne entrée Shuttle OSS figure encore dans **Réglages Système → Général → Ouverture et extensions → Ouvrir avec la session**, sélectionnez-la et cliquez sur **−**.
3. Arrêtez le pilote depuis **Réglages du pilote…** ou la barre des menus, puis quittez l’app de réglages.
4. Dans **Réglages Système → Confidentialité et sécurité**, désactivez ou supprimez l’entrée **Shuttle OSS Driver** dans **Accessibilité** et, le cas échéant, dans **Surveillance de l’entrée**. Supprimez aussi les anciennes entrées **Shuttle OSS** dans ces deux rubriques.
5. Dans le Finder, faites glisser **Shuttle OSS** du dossier **Applications** ou `~/Applications` vers la corbeille. [Guide de désinstallation d’Apple](https://support.apple.com/en-ie/102610)

Pour effacer également les préférences, les profils et les macros enregistrés sur ce Mac, quittez l’app et exécutez la commande suivante dans Terminal. Les sauvegardes exportées restent là où vous les avez enregistrées.

```sh
defaults delete io.github.clementmouchet.shuttle-oss
```

[^oss]: OSS signifie **Open Source Software** (logiciel libre).

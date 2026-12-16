(() => {
  'use strict';

  // The first column is also the source key. All translations are local UI copy.
  const languages = [
    ['zh', 'zh-CN', '简体中文'], ['en', 'en-US', 'English'], ['de', 'de-DE', 'Deutsch'],
    ['fr', 'fr-FR', 'Français'], ['ja', 'ja-JP', '日本語'], ['es', 'es-ES', 'Español'],
    ['it', 'it-IT', 'Italiano']
  ];
  const messages = {
    "译澜": ["LingoWave","LingoWave","LingoWave","LingoWave","LingoWave","LingoWave"],
    "个人同传": ["Live translation","Live-Übersetzung","Traduction en direct","リアルタイム翻訳","Traducción en vivo","Traduzione in diretta"],
    "同传记录": ["History","Verlauf","Historique","翻訳履歴","Historial","Cronologia"],
    "使用帮助": ["Help","Hilfe","Aide","ヘルプ","Ayuda","Guida"],
    "设置": ["Settings","Einstellungen","Paramètres","設定","Ajustes","Impostazioni"],
    "登录 / 注册": ["Sign in / Sign up","Anmelden / Registrieren","Connexion / Inscription","ログイン / 新規登録","Acceso / Registro","Accedi / Registrati"],
    "当前为访客": ["Guest mode","Als Gast aktiv","Mode invité","ゲストモード","Modo invitado","Modalità ospite"],
    "声音来源": ["Audio source","Audioquelle","Source audio","音声入力","Fuente de audio","Sorgente audio"],
    "测试声音": ["Test audio","Audio testen","Tester le son","音声テスト","Probar audio","Prova audio"],
    "选择声音来源": ["Choose an audio source","Tonquelle wählen","Choisir une source audio","音声入力を選択","Elige una fuente de audio","Scegli una sorgente audio"],
    "电脑声音": ["Computer audio","PC-Audio","Son du PC","PC の音声","Audio del PC","Audio del PC"],
    "看视频、听网课、旁听会议": ["Videos, classes or meetings","Videos, Kurse oder Meetings","Vidéos, cours ou réunions","動画・オンライン授業・会議の視聴","Vídeos, clases o reuniones","Video, lezioni o riunioni"],
    "麦克风": ["Microphone","Mikrofon","Micro","マイク","Micrófono","Microfono"],
    "面对面交流、现场讲座": ["In-person talks and lectures","Gespräche und Vorträge","Discussions et conférences","対面での会話や講演","Charlas y conferencias","Conversazioni e conferenze"],
    "同时收音": ["Both sources","Beide Quellen","Les deux","両方の音声","Ambas fuentes","Entrambe"],
    "线上会议、远程交流": ["Video meetings and calls","Videokonferenzen und Anrufe","Visioconférences et appels","オンライン会議や通話","Reuniones y llamadas","Riunioni e chiamate online"],
    "同传语言": ["Languages","Sprachen","Langues","通訳言語","Idiomas","Lingue"],
    "自动识别，双向互译": ["Auto-detect and translate both ways","Automatische Erkennung und Übersetzung in beide Richtungen","Détection et traduction dans les deux sens","自動判別・双方向通訳","Detección y traducción en ambos sentidos","Riconoscimento e traduzione bidirezionale"],
    "第一种语言": ["First language","Erste Sprache","Première langue","言語 1","Primer idioma","Prima lingua"],
    "第二种语言": ["Second language","Zweite Sprache","Deuxième langue","言語 2","Segundo idioma","Seconda lingua"],
    "最近同传": ["Recent sessions","Letzte Sitzungen","Sessions récentes","最近の翻訳","Sesiones recientes","Sessioni recenti"],
    "查看全部": ["View all","Alle anzeigen","Tout voir","すべて表示","Ver todo","Vedi tutto"],
    "新建同传": ["New session","Neue Sitzung","Nouvelle session","新規翻訳","Nueva traducción","Nuova traduzione"],
    "搜索标题、原文或译文": ["Search titles, transcripts or translations","Titel, Original oder Übersetzung suchen","Rechercher dans le titre, l’original ou la traduction","タイトル・原文・訳文を検索","Buscar en títulos, originales o traducciones","Cerca nei titoli, negli originali o nelle traduzioni"],
    "全部来源": ["All sources","Alle Quellen","Toutes les sources","すべての音声ソース","Todas las fuentes","Tutte le sorgenti"],
    "返回同传记录": ["Back to history","Zurück zum Verlauf","Retour à l’historique","翻訳履歴に戻る","Volver al historial","Torna alla cronologia"],
    "重命名": ["Rename","Umbenennen","Renommer","名前を変更","Renombrar","Rinomina"],
    "删除记录": ["Delete session","Sitzung löschen","Supprimer la session","履歴を削除","Eliminar sesión","Elimina sessione"],
    "悬浮字幕": ["Floating captions","Schwebende Untertitel","Sous-titres flottants","フローティング字幕","Subtítulos flotantes","Sottotitoli mobili"],
    "搜索本次字幕": ["Search these captions","Untertitel durchsuchen","Rechercher dans les sous-titres","この字幕内を検索","Buscar en estos subtítulos","Cerca in questi sottotitoli"],
    "暂停": ["Pause","Pausieren","Pause","一時停止","Pausar","Pausa"],
    "结束同传": ["End session","Beenden","Terminer","通訳を終了","Finalizar","Termina"],
    "界面语言": ["Display language","Anzeigesprache","Langue d’affichage","表示言語","Idioma de la interfaz","Lingua dell’interfaccia"],
    "字幕显示": ["Captions","Untertitel","Sous-titres","字幕の表示","Subtítulos","Sottotitoli"],
    "字幕字号": ["Caption size","Schriftgröße der Untertitel","Taille des sous-titres","字幕の文字サイズ","Tamaño del texto","Dimensione testo"],
    "默认声音来源": ["Default source","Standardquelle","Source par défaut","既定の音声入力","Fuente predeterminada","Fonte predefinita"],
    "开始第一次同传": ["Start your first session","Erste Sitzung starten","Lancer la première session","初めての翻訳を開始","Iniciar primera traducción","Avvia la prima traduzione"],
    "关闭": ["Close","Schließen","Fermer","閉じる","Cerrar","Chiudi"],
    "取消": ["Cancel","Abbrechen","Annuler","キャンセル","Cancelar","Annulla"],
    "简体中文": ["Simplified Chinese","Chinesisch (vereinfacht)","Chinois simplifié","簡体字中国語","Chino simplificado","Cinese semplificato"],
    "英语": ["English","Englisch","Anglais","英語","Inglés","Inglese"],
    "德语": ["German","Deutsch","Allemand","ドイツ語","Alemán","Tedesco"],
    "法语": ["French","Französisch","Français","フランス語","Francés","Francese"],
    "日语": ["Japanese","Japanisch","Japonais","日本語","Japonés","Giapponese"],
    "西班牙语": ["Spanish","Spanisch","Espagnol","スペイン語","Español","Spagnolo"],
    "意大利语": ["Italian","Italienisch","Italien","イタリア語","Italiano","Italiano"],
    "韩语": ["Korean","Koreanisch","Coréen","韓国語","Coreano","Coreano"],
    "双语": ["Bilingual","Zweisprachig","Bilingue","原文と訳文","Bilingües","Bilingui"],
    "仅译文": ["Translation","Übersetzung","Traduction","訳文のみ","Traducción","Traduzione"],
    "仅原文": ["Original","Original","Original","原文のみ","Original","Originale"],
    "仅翻译电脑播放的声音，不开启麦克风。": ["Translate only what your computer plays. The microphone stays off.","Nur PC-Audio übersetzen. Das Mikrofon bleibt aus.","Seul le son du PC est traduit. Le micro reste éteint.","PC で再生される音声だけを翻訳します。マイクは使用しません。","Solo se traduce el audio del PC. El micrófono permanece apagado.","Viene tradotto solo l’audio del PC. Il microfono rimane spento."],
    "仅翻译身边的对话和现场发言。": ["Translate nearby conversations and in-person talks only.","Nur Gespräche und Vorträge vor Ort übersetzen.","Seules les conversations et interventions sur place sont traduites.","周囲の会話や会場での発言だけを翻訳します。","Solo se traducen las conversaciones e intervenciones presenciales.","Vengono tradotte solo le conversazioni e le presentazioni dal vivo."],
    "同时翻译电脑和麦克风的声音。": ["Translate computer and microphone audio together.","PC-Audio und Mikrofon gleichzeitig übersetzen.","Le son du PC et du micro est traduit en même temps.","PC の音声とマイクの声を同時に翻訳します。","Se traducen a la vez el audio del PC y el micrófono.","L’audio del PC e il microfono vengono tradotti insieme."],
    "停止测试": ["Stop test","Test beenden","Arrêter le test","テストを停止","Detener prueba","Interrompi test"],
    "开始同传": ["Start translation","Übersetzung starten","Démarrer la traduction","同時通訳を開始","Iniciar traducción","Avvia traduzione"],
    "访客": ["Guest","Gast","Invité","ゲスト","Invitado","Ospite"],
    "退出登录": ["Sign out","Abmelden","Se déconnecter","ログアウト","Cerrar sesión","Esci dall’account"],
    "退出登录？": ["Sign out?","Abmelden?","Se déconnecter ?","ログアウトしますか？","¿Cerrar sesión?","Vuoi uscire?"],
    "注册": ["Sign up","Registrieren","Inscription","新規登録","Registrarse","Registrati"],
    "登录": ["Sign in","Anmelden","Se connecter","ログイン","Iniciar sesión","Accedi"],
    "显示密码": ["Show password","Passwort anzeigen","Afficher le mot de passe","パスワードを表示","Mostrar contraseña","Mostra password"],
    "隐藏密码": ["Hide password","Passwort ausblenden","Masquer le mot de passe","パスワードを隠す","Ocultar contraseña","Nascondi password"],
    "密码": ["Password","Passwort","Mot de passe","パスワード","Contraseña","Password"],
    "确认密码": ["Confirm password","Passwort bestätigen","Confirmer le mot de passe","パスワードを再入力","Confirmar contraseña","Conferma password"],
    "注册并登录": ["Create account and sign in","Konto erstellen und anmelden","Créer le compte et se connecter","登録してログイン","Crear cuenta e iniciar sesión","Crea account e accedi"],
    "两次输入的密码不一致。": ["The passwords don’t match.","Die Passwörter stimmen nicht überein.","Les mots de passe ne correspondent pas.","パスワードが一致しません。","Las contraseñas no coinciden.","Le password non coincidono."],
    "结束同传后，就能在这里回看字幕。": ["Review captions here after your session ends.","Nach der Sitzung können Sie die Untertitel hier nachlesen.","Retrouvez ici les sous-titres une fois la session terminée.","翻訳が終了すると、ここで字幕を見返せます。","Al terminar la traducción, podrás consultar aquí los subtítulos.","Al termine della traduzione potrai rileggere qui i sottotitoli."],
    "记录名称": ["Session name","Sitzungsname","Nom de la session","履歴の名前","Nombre de la sesión","Nome sessione"],
    "保存": ["Save","Speichern","Enregistrer","保存","Guardar","Salva"],
    "删除": ["Delete","Löschen","Supprimer","削除","Eliminar","Elimina"],
    "减小字号": ["Decrease font size","Schrift verkleinern","Réduire le texte","文字を小さくする","Reducir texto","Riduci carattere"],
    "增大字号": ["Increase font size","Schrift vergrößern","Agrandir le texte","文字を大きくする","Ampliar texto","Ingrandisci carattere"],
    "取消标记": ["Remove star","Markierung entfernen","Retirer des favoris","スターを外す","Quitar de destacados","Rimuovi dai preferiti"],
    "正在连接…": ["Connecting…","Verbindung wird hergestellt…","Connexion…","接続中…","Conectando…","Connessione…"],
    "继续": ["Resume","Fortsetzen","Reprendre","再開","Reanudar","Riprendi"],
    "结束本次同传？": ["End this session?","Sitzung beenden?","Terminer la session ?","翻訳を終了しますか？","¿Finalizar esta traducción?","Terminare questa traduzione?"],
    "结束并保存": ["End and save","Beenden und speichern","Terminer et enregistrer","終了して保存","Finalizar y guardar","Termina e salva"],
    "已保存至同传记录": ["Saved to History","Im Verlauf gespeichert","Session enregistrée dans l’historique","翻訳履歴に保存しました","Guardado en el historial","Salvato nella cronologia"],
    "暂停同传": ["Pause translation","Übersetzung pausieren","Suspendre la traduction","翻訳を一時停止","Pausar traducción","Sospendi traduzione"],
    "解锁": ["Unlock","Entsperren","Déverrouiller","固定解除","Desbloquear","Sblocca"],
    "锁定": ["Lock","Sperren","Verrouiller","固定","Bloquear","Blocca"],
    "点击字幕显示工具栏": ["Click the captions to show the toolbar","Zum Einblenden auf die Untertitel klicken","Cliquez sur les sous-titres pour afficher la barre","字幕をクリックしてツールバーを表示","Haz clic en los subtítulos para mostrar la barra","Fai clic sui sottotitoli per mostrare la barra"],
    "隐藏工具栏": ["Hide toolbar","Leiste ausblenden","Masquer la barre","ツールバーを隠す","Ocultar barra","Nascondi barra"],
    "返回主窗口": ["Back to main window","Zum Hauptfenster","Retour à la fenêtre principale","メイン画面に戻る","Volver a la ventana principal","Torna alla finestra principale"],
    "收起悬浮窗": ["Hide floating window","Fenster ausblenden","Masquer la fenêtre flottante","フローティングウィンドウを隠す","Ocultar ventana flotante","Nascondi finestra mobile"],
    "此账号已在本机注册，请直接登录。": ["This account already exists on this device. Please sign in.","Dieses Konto ist bereits auf diesem Gerät registriert. Melden Sie sich an.","Ce compte existe déjà sur cet appareil. Connectez-vous.","この端末に登録済みです。ログインしてください。","Esta cuenta ya existe en este dispositivo. Inicia sesión.","Questo account esiste già su questo dispositivo. Accedi."],
    "请输入有效邮箱或 11 位中国大陆手机号。": ["Enter a valid email address or an 11-digit mobile number from mainland China.","Gib eine gültige E-Mail-Adresse oder eine elfstellige Mobilnummer aus Festlandchina ein.","Saisissez une adresse e-mail valide ou un numéro de mobile de Chine continentale à 11 chiffres.","有効なメールアドレスまたは中国本土の11桁の携帯電話番号を入力してください。","Introduce un correo válido o un número de móvil de China continental de 11 dígitos.","Inserisci un indirizzo email valido o un numero di cellulare della Cina continentale di 11 cifre."],
    "密码至少需要 8 个字符，不能全是空格。": ["Use at least 8 characters, including at least one non-space character.","Das Passwort muss mindestens 8 Zeichen enthalten und darf nicht nur aus Leerzeichen bestehen.","Le mot de passe doit contenir au moins 8 caractères et ne peut pas être constitué uniquement d’espaces.","パスワードは8文字以上で、空白以外の文字を1文字以上含めてください。","Usa al menos 8 caracteres. La contraseña no puede contener solo espacios.","Usa almeno 8 caratteri. La password non può contenere solo spazi."],
    "本机未找到此账号，请先注册本地账号。": ["Account not found on this device. Create a local account first.","Konto nicht auf diesem Gerät gefunden. Erstellen Sie zuerst ein lokales Konto.","Compte introuvable sur cet appareil. Créez d’abord un compte local.","この端末にアカウントが見つかりません。先にローカルアカウントを作成してください。","No se encontró la cuenta en este dispositivo. Crea primero una cuenta local.","Account non trovato sul dispositivo. Crea prima un account locale."],
    "密码错误或本地账号文件已损坏。": ["The password is incorrect or the local account file is damaged.","Das Passwort ist falsch oder die lokale Kontodatei ist beschädigt.","Le mot de passe est incorrect ou le fichier du compte local est endommagé.","パスワードが正しくないか、ローカルアカウントのファイルが破損しています。","La contraseña es incorrecta o el archivo de la cuenta local está dañado.","La password è errata o il file dell’account locale è danneggiato."],
    "仅转写": ["Transcription only","Nur Transkription","Transcription seule","文字起こしのみ","Solo transcripción","Solo trascrizione"],
    "译澜 · LingoWave": ["LingoWave","LingoWave","LingoWave","LingoWave","LingoWave","LingoWave"],
    "同传": ["Live","Live","En direct","同時通訳","En directo","In diretta"],
    "偏好": ["Preferences","Einstellungen","Préférences","環境設定","Preferencias","Preferenze"],
    "访客与本地账号": ["Guest and local accounts","Gast und lokale Konten","Invité et comptes locaux","ゲストとローカルアカウント","Invitado y cuentas locales","Ospite e account locali"],
    "本机识别与翻译": ["On-device recognition and translation","Lokale Erkennung und Übersetzung","Reconnaissance et traduction locales","端末内で認識と翻訳","Reconocimiento y traducción locales","Riconoscimento e traduzione locali"],
    "准备语言": ["Prepare languages","Sprachen vorbereiten","Préparer les langues","言語を準備","Preparar idiomas","Prepara lingue"],
    "首次使用需联网下载语言包。准备好后，点击开始同传。": ["Connect to download language packs the first time. When ready, select Start translation.","Laden Sie die Sprachpakete beim ersten Mal online herunter. Wählen Sie dann „Übersetzung starten“.","Connectez-vous pour télécharger les langues à la première utilisation, puis lancez la traduction.","初回はインターネットに接続して言語パックをダウンロードし、「同時通訳を開始」を押します。","Necesitas conexión para descargar los idiomas la primera vez. Después, pulsa «Iniciar traducción».","Collegati per scaricare le lingue al primo utilizzo, poi seleziona «Avvia traduzione»."],
    "搜索所有同传记录": ["Search history","Verlauf durchsuchen","Rechercher dans l’historique","すべての履歴を検索","Buscar en el historial","Cerca nella cronologia"],
    "有标记": ["With stars","Mit Stern","Avec favoris","スターあり","Con destacados","Con preferiti"],
    "筛选声音来源": ["Filter by audio source","Nach Audioquelle filtern","Filtrer par source audio","音声ソースで絞り込む","Filtrar por fuente de audio","Filtra per sorgente audio"],
    "导出": ["Export","Exportieren","Exporter","書き出す","Exportar","Esporta"],
    "在其他应用上方显示字幕": ["Show captions above other apps","Untertitel über anderen Apps anzeigen","Afficher les sous-titres au-dessus des autres applications","他のアプリの上に字幕を表示","Mostrar subtítulos sobre otras aplicaciones","Mostra i sottotitoli sopra le altre app"],
    "仅看标记": ["Starred only","Nur markierte","Favoris","スターのみ","Solo destacados","Solo preferiti"],
    "字幕": ["Captions","Untertitel","Sous-titres","字幕","Subtítulos","Sottotitoli"],
    "回到最新字幕": ["Jump to latest","Zum neuesten Untertitel","Derniers sous-titres","最新の字幕に戻る","Ir a los últimos subtítulos","Torna agli ultimi sottotitoli"],
    "本地账号": ["Local account","Lokales Konto","Compte local","ローカルアカウント","Cuenta local","Account locale"],
    "语言与字幕": ["Language and captions","Sprache und Untertitel","Langue et sous-titres","言語と字幕","Idioma y subtítulos","Lingua e sottotitoli"],
    "同时应用于主窗口和悬浮字幕": ["Applies to the main window and floating captions","Gilt für Hauptfenster und schwebende Untertitel","Pour la fenêtre principale et les sous-titres flottants","メイン画面とフローティング字幕の両方に適用","Se aplica a la ventana principal y a los subtítulos flotantes","Vale per la finestra principale e i sottotitoli mobili"],
    "数据与隐私": ["Data and privacy","Daten und Datenschutz","Données et confidentialité","データとプライバシー","Datos y privacidad","Dati e privacy"],
    "仅保留字幕": ["Only captions are saved","Nur Untertitel werden gespeichert","Seuls les sous-titres sont conservés","字幕のみ保存","Solo se guardan los subtítulos","Si salvano solo i sottotitoli"],
    "本机处理声音，不保存录音。字幕保存在当前 Chrome 配置文件，清除网站数据会移除记录。重要内容请及时导出。": ["Audio is processed on this device and never recorded. Captions are saved in this Chrome profile. Clearing site data deletes your history. Export important sessions first.","Audio wird lokal verarbeitet und nicht gespeichert. Die Untertitel liegen in diesem Chrome-Profil. Beim Löschen der Websitedaten geht der Verlauf verloren. Exportieren Sie wichtige Sitzungen vorher.","L’audio est traité sur cet appareil sans être enregistré. Les sous-titres sont conservés dans ce profil Chrome. Effacer les données du site supprime l’historique. Exportez d’abord les sessions importantes.","音声は端末内で処理し、録音は保存しません。字幕はこの Chrome プロフィールに保存されます。サイトデータを消去すると履歴も消えるため、大切な記録は先に書き出してください。","El audio se procesa en este dispositivo y no se graba. Los subtítulos se guardan en este perfil de Chrome. Borrar los datos del sitio elimina el historial. Exporta antes las sesiones importantes.","L’audio viene elaborato sul dispositivo e non viene registrato. I sottotitoli restano in questo profilo Chrome. Se cancelli i dati del sito perdi la cronologia. Esporta prima le sessioni importanti."],
    "1　选择声音和语言": ["1　Choose audio and languages","1　Audio und Sprachen wählen","1　Choisir la source et les langues","1　音声と言語を選択","1　Elige el audio y los idiomas","1　Scegli audio e lingue"],
    "看视频时选「电脑声音」，面对面交流时选「麦克风」。线上开会时选「同时收音」，就能听到电脑和麦克风的声音。": ["Choose Computer audio for videos or Microphone for in-person conversations. For online meetings, choose Both sources to capture your computer and microphone together.","Wählen Sie „PC-Audio“ für Videos oder „Mikrofon“ für Gespräche vor Ort. Für Online-Meetings erfasst „Beide Quellen“ PC-Audio und Mikrofon zusammen.","Choisissez « Son du PC » pour les vidéos ou « Microphone » pour les échanges en personne. En réunion en ligne, « Les deux » capte le son du PC et le micro.","動画は「PC の音声」、対面の会話は「マイク」を選びます。オンライン会議では「両方の音声」で PC とマイクを同時に使用できます。","Elige «Audio del PC» para vídeos o «Micrófono» para hablar en persona. Para reuniones en línea, «Ambas fuentes» capta el PC y el micrófono a la vez.","Scegli «Audio del PC» per i video o «Microfono» per parlare di persona. Nelle riunioni online «Entrambe» usa insieme l’audio del PC e il microfono."],
    "2　准备语言": ["2　Prepare languages","2　Sprachen vorbereiten","2　Préparer les langues","2　言語を準備","2　Prepara los idiomas","2　Prepara le lingue"],
    "选好两种语言，点击「准备语言」。首次使用需要联网下载两种语言的语音包和互译包。下载期间请保持应用开启。": ["Select both languages and choose Prepare languages. The first time, you need an internet connection to download speech and translation packs for both directions. Keep the app open until the download finishes.","Wählen Sie beide Sprachen und klicken Sie auf „Sprachen vorbereiten“. Beim ersten Mal werden online Sprach- und Übersetzungspakete für beide Richtungen geladen. Lassen Sie die App geöffnet, bis der Download abgeschlossen ist.","Choisissez deux langues et cliquez sur « Préparer les langues ». Au premier usage, une connexion est requise pour télécharger les fichiers de reconnaissance et de traduction dans les deux sens. Gardez l’application ouverte pendant le téléchargement.","2 言語を選び「言語を準備」を押します。初回はインターネットに接続して両言語の音声パックと双方向の翻訳パックをダウンロードします。完了するまでアプリを開いたままにしてください。","Elige los dos idiomas y pulsa «Preparar idiomas». La primera vez necesitas conexión para descargar los paquetes de voz y traducción en ambos sentidos. Mantén la aplicación abierta durante la descarga.","Scegli le due lingue e seleziona «Prepara lingue». La prima volta serve una connessione per scaricare i pacchetti vocali e di traduzione in entrambe le direzioni. Tieni aperta l’app fino al termine."],
    "3　授权并开始": ["3　Start and allow access","3　Starten und Zugriff erlauben","3　Démarrer et autoriser l’accès","3　開始してアクセスを許可","3　Inicia y permite el acceso","3　Avvia e consenti l’accesso"],
    "点击「开始同传」。翻译电脑声音时，选择正在播放的标签页或整个屏幕，并开启共享音频。仅共享某个窗口时可能没有声音。选择麦克风时，允许访问麦克风。": ["Select Start translation. For computer audio, share the playing tab or the entire screen with audio enabled. Sharing a single window may omit sound. For microphone audio, allow microphone access.","Klicken Sie auf „Übersetzung starten“. Teilen Sie für PC-Audio den abspielenden Tab oder den ganzen Bildschirm mit Ton. Ein einzelnes Fenster überträgt eventuell keinen Ton. Erlauben Sie bei Bedarf den Mikrofonzugriff.","Cliquez sur « Démarrer la traduction ». Pour le son du PC, partagez l’onglet en lecture ou l’écran entier en activant le son. Partager une fenêtre seule peut exclure le son. Pour le micro, autorisez son accès.","「同時通訳を開始」を押します。PC の音声は、再生中のタブか画面全体を選んで音声の共有をオンにします。ウィンドウだけでは音声が共有されない場合があります。マイクを使う場合はアクセスを許可してください。","Pulsa «Iniciar traducción». Para el audio del PC, comparte la pestaña que se está reproduciendo o toda la pantalla y activa el audio. Al compartir solo una ventana puede faltar el sonido. Si usas el micrófono, permite el acceso.","Seleziona «Avvia traduzione». Per l’audio del PC condividi la scheda in riproduzione o lo schermo intero con l’audio attivo. Una finestra singola potrebbe escludere l’audio. Per il microfono consenti l’accesso."],
    "常见问题": ["FAQ","Häufige Fragen","Questions fréquentes","よくある質問","Preguntas frecuentes","Domande frequenti"],
    "两个人怎么互译？": ["How do two people talk in different languages?","Wie sprechen zwei Personen in unterschiedlichen Sprachen?","Comment parler à deux dans deux langues ?","2 人で異なる言語を話すには？","¿Cómo se conversa en dos idiomas?","Come si conversa in due lingue?"],
    "选好两种语言即可。每个声音来源都会自动识别这两种语言，并翻译成另一种。交替说完整的句子，识别效果更好。": ["Choose the two languages. Each audio source detects which language is spoken and translates into the other. Take turns speaking in full sentences for best results.","Wählen Sie beide Sprachen. Jede Audioquelle erkennt automatisch die gesprochene Sprache und übersetzt in die andere. Sprechen Sie abwechselnd in ganzen Sätzen.","Choisissez deux langues. Pour chaque source, la langue parlée est détectée puis traduite dans l’autre. Parlez à tour de rôle en phrases complètes pour de meilleurs résultats.","2 言語を選ぶだけです。どの音声ソースでも話した言語を自動で判別し、もう一方に翻訳します。交互に 1 文ずつ話すと認識しやすくなります。","Elige los dos idiomas. Cada fuente de audio detecta el idioma hablado y traduce al otro. Para mejorar el resultado, hablad por turnos con frases completas.","Scegli le due lingue. Ogni sorgente riconosce automaticamente la lingua parlata e traduce nell’altra. Per risultati migliori parlate a turno con frasi complete."],
    "怎样标记重要内容？": ["How do I mark important moments?","Wie markiere ich wichtige Stellen?","Comment marquer les passages importants ?","大切な字幕を残すには？","¿Cómo destaco un momento importante?","Come evidenzio i passaggi importanti?"],
    "点击某句字幕旁的星标，再次点击可取消。回看记录时选择「仅看标记」，就能快速找到这些句子。": ["Click the star beside a caption to mark it or remove the mark. When reviewing a session, choose Starred only to find these captions.","Klicken Sie auf den Stern neben einem Untertitel, um die Markierung ein- oder auszuschalten. Mit „Nur markierte“ finden Sie diese Stellen im Verlauf.","Cliquez sur l’étoile à côté d’un sous-titre pour l’ajouter aux favoris ou l’en retirer. Pour le retrouver, sélectionnez « Favoris » dans la session.","字幕の横の星を押すとスターが付き、もう一度押すと解除できます。履歴で「スターのみ」を選ぶとすぐに見つかります。","Pulsa la estrella junto a un subtítulo para destacarlo o quitar la marca. Al revisar la sesión, elige «Solo destacados» para encontrarlo.","Seleziona la stella accanto a un sottotitolo per aggiungerlo ai preferiti o rimuoverlo. Rivedendo la sessione, scegli «Solo preferiti» per ritrovarlo."],
    "听不到声音怎么办？": ["What if there’s no audio?","Was tun, wenn der Ton fehlt?","Que faire en l’absence de son ?","音が入らない場合は？","¿Qué hago si no hay audio?","Cosa fare se manca l’audio?"],
    "回到首页，点「测试声音」，播放音频或说一句话，观察音量条是否变化。检查 Windows 输入设备、Chrome 权限和共享音频选项。测试结束后会释放设备，开始同传时需要再次选择共享内容。": ["On the home screen, choose Test audio, play audio or speak, and watch the level meter. Check your Windows input device, Chrome permissions and audio sharing. The test releases the device, so choose what to share again when you start.","Wählen Sie auf der Startseite „Audio testen“. Spielen Sie Ton ab oder sprechen Sie und prüfen Sie den Pegel. Prüfen Sie das Windows-Eingabegerät, Chrome-Berechtigungen und die Audiofreigabe. Nach dem Test wird das Gerät freigegeben. Wählen Sie beim Start die Freigabe erneut.","Sur l’accueil, choisissez « Tester le son ». Parlez ou lancez un son et surveillez le niveau. Vérifiez le périphérique d’entrée Windows, les autorisations Chrome et le partage du son. Le test libère le périphérique. Choisissez à nouveau le contenu à partager au démarrage.","ホームで「音声テスト」を選び、音声を再生するか話しかけて音量バーを確認します。Windows の入力デバイス、Chrome の権限、音声共有の設定も確認してください。テスト後に接続が解除されるため、開始時に再度共有対象を選んでください。","En Inicio, pulsa «Probar audio», reproduce un sonido o habla y observa el nivel. Revisa la entrada de Windows, los permisos de Chrome y la opción de compartir audio. La prueba libera el dispositivo. Al iniciar, vuelve a elegir qué compartir.","Nella pagina iniziale seleziona «Prova audio». Riproduci un suono o parla e osserva il livello. Controlla l’ingresso di Windows, i permessi di Chrome e la condivisione audio. Il test rilascia il dispositivo. Scegli di nuovo cosa condividere all’avvio."],
    "如何只看悬浮字幕？": ["How do I show only floating captions?","Wie sehe ich nur schwebende Untertitel?","Comment afficher uniquement les sous-titres flottants ?","フローティング字幕だけを見るには？","¿Cómo veo solo los subtítulos flotantes?","Come vedo solo i sottotitoli mobili?"],
    "同传中点击「悬浮字幕」，用标题栏拖动位置。点锁定可防止误触同传控件，仍可通过系统标题栏移动和调整窗口。点击隐藏收起工具栏，单击字幕即可恢复。": ["Select Floating captions during a session. Drag the title bar to move the window. Lock disables the session controls while still letting you move and resize the window. Hide collapses the toolbar. Click the captions to restore it.","Wählen Sie in der Sitzung „Schwebende Untertitel“ und ziehen Sie die Titelleiste. Die Sperre schützt vor Fehlklicks, das Fenster bleibt verschiebbar und skalierbar. Blenden Sie die Leiste aus und klicken Sie auf den Untertitel, um sie wieder einzublenden.","Pendant la session, ouvrez « Sous-titres flottants » et faites glisser la barre de titre. Le verrouillage désactive les commandes sans empêcher de déplacer ou redimensionner la fenêtre. Masquez la barre, puis cliquez sur les sous-titres pour la réafficher.","通訳中に「フローティング字幕」を選び、タイトルバーで移動します。ロック中も移動やサイズ変更ができます。ツールバーを非表示にした後は、字幕をクリックすると再表示されます。","En la sesión, elige «Subtítulos flotantes» y arrastra la barra de título. Bloquear desactiva los controles sin impedir mover o cambiar el tamaño de la ventana. Oculta la barra y pulsa los subtítulos para recuperarla.","Durante la sessione scegli «Sottotitoli mobili» e trascina la barra del titolo. Il blocco disabilita i comandi ma permette di spostare e ridimensionare la finestra. Nascondi la barra e premi i sottotitoli per ripristinarla."],
    "记录保存在哪里？": ["Where are sessions saved?","Wo werden Sitzungen gespeichert?","Où les sessions sont-elles conservées ?","履歴はどこに保存されますか？","¿Dónde se guardan las sesiones?","Dove vengono salvate le sessioni?"],
    "记录留在本机当前 Chrome 配置文件中，不会同步到云端。访客记录无需密码即可查看。登录本地账号后会切换到该账号的记录。需要备份时，在记录详情中导出 TXT 文本或 SRT 字幕文件。": ["History stays in this Chrome profile with no cloud sync. Guest sessions need no password. Sign in to a local account to see its sessions. To back one up, export TXT text or SRT subtitles from its details.","Der Verlauf bleibt in diesem Chrome-Profil und wird nicht mit der Cloud synchronisiert. Gastdaten sind ohne Passwort sichtbar. Melden Sie sich lokal für Ihren eigenen Verlauf an. Exportieren Sie als Sicherung TXT-Text oder SRT-Untertitel aus den Sitzungsdetails.","L’historique reste dans ce profil Chrome, sans synchronisation dans le cloud. Les sessions invité sont visibles sans mot de passe. Connectez-vous à un compte local pour voir les siennes. Exportez le texte TXT ou les sous-titres SRT depuis le détail d’une session pour la sauvegarder.","履歴はこの Chrome プロフィールに保存され、クラウドに同期されません。ゲストの履歴はパスワード不要です。ローカルアカウントにログインすると、その履歴に切り替わります。バックアップには履歴の詳細から TXT または SRT を書き出してください。","El historial queda en este perfil de Chrome y no se sincroniza en la nube. El historial de invitado no requiere contraseña. Inicia sesión en una cuenta local para ver sus datos. Para crear una copia, exporta texto TXT o subtítulos SRT desde los detalles.","La cronologia rimane in questo profilo Chrome senza sincronizzazione cloud. Le sessioni ospite si vedono senza password. Accedi a un account locale per vederne le sessioni. Per una copia di sicurezza esporta il testo TXT o i sottotitoli SRT dai dettagli."],
    "确认": ["Confirm","Bestätigen","Confirmer","確認","Confirmar","Conferma"],
    "应用文件不完整。请重新解压整个安装包后打开。": ["Some app files are missing. Extract the entire package again and reopen the app.","App-Dateien fehlen. Entpacken Sie das gesamte Paket erneut und öffnen Sie die App.","Des fichiers manquent. Décompressez à nouveau le paquet complet, puis rouvrez l’application.","アプリのファイルが不足しています。パッケージ全体を再展開してから開いてください。","Faltan archivos. Extrae de nuevo el paquete completo y vuelve a abrir la aplicación.","Mancano alcuni file. Estrai di nuovo l’intero pacchetto e riapri l’app."],
    "取消准备": ["Cancel setup","Vorbereitung abbrechen","Annuler la préparation","準備を中止","Cancelar preparación","Annulla preparazione"],
    "取消启动": ["Cancel start","Start abbrechen","Annuler le démarrage","開始を中止","Cancelar inicio","Annulla avvio"],
    "请先结束本次同传。": ["End the current session first.","Beenden Sie zuerst die aktuelle Sitzung.","Terminez d’abord la session en cours.","先に現在の同時通訳を終了してください。","Finaliza antes la sesión actual.","Termina prima la sessione in corso."],
    "请先完成或取消当前操作。": ["Finish or cancel the current action first.","Schließen Sie den aktuellen Vorgang ab oder brechen Sie ihn ab.","Terminez ou annulez d’abord l’opération en cours.","現在の操作を完了またはキャンセルしてください。","Termina o cancela primero la acción actual.","Completa o annulla prima l’operazione in corso."],
    "语言已就绪，开始后请允许访问麦克风。": ["Languages ready. Allow microphone access when you start.","Sprachen bereit. Erlauben Sie beim Start den Mikrofonzugriff.","Langues prêtes. Autorisez le micro au démarrage.","言語の準備ができました。開始時にマイクへのアクセスを許可してください。","Idiomas listos. Permite el acceso al micrófono al iniciar.","Lingue pronte. Consenti l’accesso al microfono all’avvio."],
    "语言已就绪，开始后请选择共享内容并勾选共享音频。": ["Languages ready. When you start, choose what to share and include audio.","Sprachen bereit. Wählen Sie beim Start die Freigabe mit Audio.","Langues prêtes. Au démarrage, choisissez le contenu à partager et activez le son.","言語の準備ができました。開始時に共有する内容を選び、音声共有をオンにしてください。","Idiomas listos. Al iniciar, elige qué compartir e incluye el audio.","Lingue pronte. All’avvio scegli cosa condividere e includi l’audio."],
    "操作未完成，请重试。": ["Action incomplete. Try again.","Vorgang nicht abgeschlossen. Bitte erneut versuchen.","Opération inachevée. Réessayez.","操作を完了できませんでした。もう一度お試しください。","La operación no se completó. Inténtalo de nuevo.","Operazione non completata. Riprova."],
    "本地账号 · 记录只在本机可用": ["Local account · History on this device only","Lokales Konto · Verlauf nur auf diesem Gerät","Compte local · Historique sur cet appareil uniquement","ローカルアカウント · 履歴はこの端末のみ","Cuenta local · Historial solo en este dispositivo","Account locale · Cronologia solo su questo dispositivo"],
    "访客记录无需密码即可查看。登录后切换到该账号的记录。": ["Guest history is visible without a password. Sign in to view your account history.","Der Gastverlauf ist ohne Passwort sichtbar. Melden Sie sich für Ihren eigenen Verlauf an.","L’historique invité est visible sans mot de passe. Connectez-vous pour voir votre historique.","ゲストの履歴はパスワードなしで表示できます。ログインするとそのアカウントの履歴に切り替わります。","El historial de invitado se ve sin contraseña. Inicia sesión para ver el de tu cuenta.","La cronologia ospite è visibile senza password. Accedi per vedere quella del tuo account."],
    "请先结束同传、准备或测试，再切换账号。": ["End the session, setup or audio test before switching accounts.","Beenden Sie vor dem Kontowechsel die Sitzung, Vorbereitung oder den Audiotest.","Terminez la session, la préparation ou le test avant de changer de compte.","アカウントの切り替え前に、通訳、準備、テストを終了してください。","Finaliza la sesión, la preparación o la prueba antes de cambiar de cuenta.","Termina la sessione, la preparazione o la prova prima di cambiare account."],
    "退出后将切换到访客记录。使用本地账号和密码即可重新查看你的记录。": ["Signing out switches to guest history. Sign back in with your local account and password to view your sessions.","Nach der Abmeldung sehen Sie den Gastverlauf. Melden Sie sich mit Ihrem lokalen Konto und Passwort erneut an, um Ihre Sitzungen zu sehen.","La déconnexion affiche l’historique invité. Reconnectez-vous avec votre compte local et votre mot de passe pour revoir vos sessions.","ログアウトするとゲストの履歴に切り替わります。再度表示するにはローカルアカウントとパスワードでログインしてください。","Al cerrar sesión verás el historial de invitado. Vuelve a entrar con tu cuenta local y contraseña para consultar tus sesiones.","Uscendo vedrai la cronologia ospite. Accedi di nuovo con account locale e password per vedere le tue sessioni."],
    "中国大陆手机号或邮箱": ["Mainland China mobile number or email","Mobilnummer (Festlandchina) oder E-Mail","Mobile de Chine continentale ou e-mail","中国本土の携帯番号またはメールアドレス","Móvil de China continental o correo electrónico","Cellulare della Cina continentale o email"],
    "至少 8 个字符": ["At least 8 characters","Mindestens 8 Zeichen","8 caractères minimum","8 文字以上","Al menos 8 caracteres","Almeno 8 caratteri"],
    "请再次输入密码": ["Re-enter password","Passwort wiederholen","Répétez le mot de passe","パスワードを再入力","Repite la contraseña","Ripeti la password"],
    "手机号或邮箱": ["Mobile number or email","Mobilnummer oder E-Mail","Téléphone ou e-mail","携帯電話番号またはメールアドレス","Móvil o correo electrónico","Cellulare o email"],
    "账号仅用于区分本机记录，与线上账号独立。请妥善保管密码，遗忘后无法找回。": ["This account separates history on this device and is independent of any online account. Keep your password safe. It cannot be recovered.","Dieses Konto trennt lokale Verläufe und ist unabhängig von Onlinekonten. Bewahren Sie Ihr Passwort sicher auf. Es kann nicht wiederhergestellt werden.","Ce compte sépare les historiques locaux, indépendamment de tout compte en ligne. Gardez votre mot de passe en lieu sûr. Il ne peut pas être récupéré.","このアカウントは端末の履歴を分けるためのもので、オンラインアカウントとは別です。パスワードは復旧できないため大切に保管してください。","Esta cuenta separa los historiales del dispositivo y es independiente de las cuentas en línea. Guarda bien la contraseña. No se puede recuperar.","Questo account separa le cronologie locali ed è indipendente dagli account online. Conserva la password al sicuro. Non è possibile recuperarla."],
    "已登录本地账号": ["Signed in locally","Lokal angemeldet","Connexion locale réussie","ローカルアカウントにログインしました","Sesión local iniciada","Accesso locale effettuato"],
    "请先完成当前操作。": ["Finish the current action first.","Schließen Sie zuerst den aktuellen Vorgang ab.","Terminez d’abord l’action en cours.","現在の操作を完了してください。","Termina antes la acción actual.","Completa prima l’operazione in corso."],
    "没有匹配的记录，请调整筛选条件。": ["No matching sessions. Adjust your filters.","Keine passenden Sitzungen. Passen Sie die Filter an.","Aucune session trouvée. Modifiez les filtres.","一致する履歴がありません。絞り込み条件を変更してください。","No hay coincidencias. Ajusta los filtros.","Nessuna sessione trovata. Modifica i filtri."],
    "正在同传": ["Live","Live","En direct","同時通訳中","En directo","In diretta"],
    "输入记录名称": ["Enter a session name","Sitzungsnamen eingeben","Nom de la session","履歴名を入力","Nombre de la sesión","Nome della sessione"],
    "请输入记录名称。": ["Enter a session name.","Geben Sie einen Sitzungsnamen ein.","Saisissez un nom de session.","履歴名を入力してください。","Escribe un nombre para la sesión.","Inserisci un nome per la sessione."],
    "删除记录？": ["Delete this session?","Sitzung löschen?","Supprimer cette session ?","履歴を削除しますか？","¿Eliminar esta sesión?","Eliminare questa sessione?"],
    "这条记录及其全部字幕将被永久删除，无法恢复。": ["This session and all its captions will be permanently deleted. This cannot be undone.","Diese Sitzung und alle Untertitel werden endgültig gelöscht. Dies kann nicht rückgängig gemacht werden.","La session et tous ses sous-titres seront définitivement supprimés. Cette action est irréversible.","この履歴とすべての字幕は完全に削除され、復元できません。","Se eliminarán la sesión y todos sus subtítulos de forma permanente. Esta acción no se puede deshacer.","La sessione e tutti i sottotitoli saranno eliminati definitivamente. L’azione è irreversibile."],
    "没有可导出的字幕。": ["No captions to export.","Keine Untertitel zum Exportieren.","Aucun sous-titre à exporter.","書き出す字幕がありません。","No hay subtítulos para exportar.","Nessun sottotitolo da esportare."],
    "TXT 文本": ["TXT text","TXT-Text","Texte TXT","TXT テキスト","Texto TXT","Testo TXT"],
    "SRT 字幕": ["SRT subtitles","SRT-Untertitel","Sous-titres SRT","SRT 字幕","Subtítulos SRT","Sottotitoli SRT"],
    "导出字幕": ["Export captions","Untertitel exportieren","Exporter les sous-titres","字幕を書き出す","Exportar subtítulos","Esporta sottotitoli"],
    "文件格式": ["File format","Dateiformat","Format de fichier","ファイル形式","Formato de archivo","Formato file"],
    "字幕内容": ["Caption content","Untertitelinhalt","Contenu des sous-titres","字幕の内容","Contenido de subtítulos","Contenuto dei sottotitoli"],
    "导出文件包含完整记录，不受搜索条件影响。请妥善保存。": ["Exports include the full session regardless of search filters. Store the file safely.","Der Export enthält die gesamte Sitzung unabhängig von Suchfiltern. Bewahren Sie die Datei sicher auf.","L’export contient toute la session, quels que soient les filtres. Conservez le fichier en lieu sûr.","検索条件にかかわらず履歴全体を書き出します。ファイルは安全に保管してください。","La exportación incluye toda la sesión sin aplicar los filtros de búsqueda. Guarda el archivo en un lugar seguro.","L’esportazione include l’intera sessione indipendentemente dai filtri di ricerca. Conserva il file al sicuro."],
    "标记字幕": ["Star caption","Untertitel markieren","Ajouter aux favoris","字幕にスターを付ける","Destacar subtítulo","Aggiungi ai preferiti"],
    "没有标记的字幕。": ["No starred captions.","Keine markierten Untertitel.","Aucun sous-titre en favori.","スター付きの字幕はありません。","No hay subtítulos destacados.","Nessun sottotitolo preferito."],
    "没有匹配的字幕。": ["No matching captions.","Keine passenden Untertitel.","Aucun sous-titre trouvé.","一致する字幕がありません。","No se encontraron subtítulos.","Nessun sottotitolo trovato."],
    "正在聆听，识别到语音后会在这里显示字幕。": ["Listening. Captions will appear here when speech is detected.","Hört zu. Untertitel erscheinen hier, sobald Sprache erkannt wird.","À l’écoute. Les sous-titres apparaîtront ici dès qu’une voix sera détectée.","音声を待っています。話し声を認識するとここに字幕が表示されます。","Escuchando. Aquí aparecerán los subtítulos al detectar voz.","In ascolto. I sottotitoli appariranno qui al rilevamento della voce."],
    "检测到声音，测试已结束。": ["Audio detected. Test complete.","Ton erkannt. Test beendet.","Son détecté. Test terminé.","音声を検出しました。テストを終了します。","Audio detectado. Prueba finalizada.","Audio rilevato. Prova terminata."],
    "请说话或播放声音，10 秒后自动停止。": ["Speak or play audio. The test stops after 10 seconds.","Sprechen Sie oder spielen Sie Ton ab. Der Test endet nach 10 Sekunden.","Parlez ou lancez un son. Le test s’arrête après 10 secondes.","話しかけるか音声を再生してください。10 秒後に自動で終了します。","Habla o reproduce audio. La prueba se detiene a los 10 segundos.","Parla o riproduci un suono. La prova termina dopo 10 secondi."],
    "测试已取消。": ["Test canceled.","Test abgebrochen.","Test annulé.","テストを中止しました。","Prueba cancelada.","Prova annullata."],
    "已取消准备，可重新准备语言。": ["Setup canceled. You can prepare languages again.","Vorbereitung abgebrochen. Sie können die Sprachen erneut vorbereiten.","Préparation annulée. Vous pouvez préparer les langues à nouveau.","準備を中止しました。言語はもう一度準備できます。","Preparación cancelada. Puedes volver a preparar los idiomas.","Preparazione annullata. Puoi preparare di nuovo le lingue."],
    "语言已就绪，点「继续」重新授权。": ["Languages ready. Select Resume to allow access again.","Sprachen bereit. Wählen Sie „Fortsetzen“, um den Zugriff erneut zu erlauben.","Langues prêtes. Choisissez « Reprendre » pour réautoriser l’accès.","言語の準備ができました。「再開」でアクセスを再度許可してください。","Idiomas listos. Pulsa «Reanudar» para volver a permitir el acceso.","Lingue pronte. Seleziona «Riprendi» per autorizzare di nuovo l’accesso."],
    "已取消启动。若仍有权限提示，请关闭提示后重试。": ["Start canceled. Close any remaining permission prompts and try again.","Start abgebrochen. Schließen Sie offene Berechtigungsanfragen und versuchen Sie es erneut.","Démarrage annulé. Fermez les demandes d’autorisation restantes et réessayez.","開始を中止しました。権限の確認画面が残っている場合は閉じて再試行してください。","Inicio cancelado. Cierra las solicitudes de permiso que sigan abiertas e inténtalo de nuevo.","Avvio annullato. Chiudi eventuali richieste di autorizzazione ancora aperte e riprova."],
    "自动保存失败。": ["Autosave failed.","Automatisches Speichern fehlgeschlagen.","Échec de l’enregistrement automatique.","自動保存に失敗しました。","Error de guardado automático.","Salvataggio automatico non riuscito."],
    "结束时可导出备份。": ["You can export a backup when you end the session.","Beim Beenden können Sie eine Sicherung exportieren.","Vous pourrez exporter une copie à la fin de la session.","終了時にバックアップを書き出せます。","Puedes exportar una copia de seguridad al finalizar.","Puoi esportare una copia di sicurezza al termine."],
    "已暂停收音。继续时需重新授权声音来源。": ["Audio paused. Allow access to the source again when you resume.","Audio pausiert. Erlauben Sie beim Fortsetzen erneut den Zugriff auf die Quelle.","Audio en pause. Autorisez à nouveau la source à la reprise.","音声の取り込みを一時停止しました。再開時にもう一度アクセスを許可してください。","Audio en pausa. Al reanudar, vuelve a permitir el acceso a la fuente.","Audio in pausa. Alla ripresa consenti di nuovo l’accesso alla sorgente."],
    "声音采集中断，已暂停同传。": ["Audio interrupted. Session paused.","Audio unterbrochen. Sitzung pausiert.","Audio interrompu. Session en pause.","音声が途切れたため同時通訳を一時停止しました。","Audio interrumpido. Sesión en pausa.","Audio interrotto. Sessione in pausa."],
    "请点击「准备语言」，再继续同传。": ["Choose Prepare languages before resuming.","Wählen Sie vor dem Fortsetzen „Sprachen vorbereiten“.","Sélectionnez « Préparer les langues » avant de reprendre.","「言語を準備」を押してから再開してください。","Pulsa «Preparar idiomas» antes de reanudar.","Seleziona «Prepara lingue» prima di riprendere."],
    "请点击「继续」，重新开启麦克风。": ["Select Resume to turn the microphone back on.","Wählen Sie „Fortsetzen“, um das Mikrofon wieder einzuschalten.","Choisissez « Reprendre » pour réactiver le micro.","「再開」でマイクを再度オンにしてください。","Pulsa «Reanudar» para volver a activar el micrófono.","Seleziona «Riprendi» per riattivare il microfono."],
    "请点击「继续」，重新选择共享内容并勾选共享音频。": ["Select Resume, choose what to share again and include audio.","Wählen Sie „Fortsetzen“ und geben Sie den Inhalt erneut mit Audio frei.","Choisissez « Reprendre », sélectionnez à nouveau le contenu et activez le partage audio.","「再開」で共有する内容を選び直し、音声共有をオンにしてください。","Pulsa «Reanudar», vuelve a elegir qué compartir e incluye el audio.","Seleziona «Riprendi», scegli di nuovo cosa condividere e includi l’audio."],
    "同传已暂停": ["Paused","Pausiert","En pause","一時停止中","En pausa","In pausa"],
    "正在暂停…": ["Pausing…","Wird pausiert…","Mise en pause…","一時停止しています…","Pausando…","Pausa in corso…"],
    "正在准备…": ["Preparing…","Vorbereitung…","Préparation…","準備中…","Preparando…","Preparazione…"],
    "正在保存…": ["Saving…","Wird gespeichert…","Enregistrement…","保存中…","Guardando…","Salvataggio…"],
    "结束后可在「同传记录」中回看已生成的字幕。": ["Review the captions in History after you end the session.","Nach dem Beenden finden Sie die Untertitel im Verlauf.","Retrouvez les sous-titres dans l’historique à la fin de la session.","終了後、履歴で字幕を確認できます。","Al terminar, podrás consultar los subtítulos en el historial.","Al termine puoi rivedere i sottotitoli nella cronologia."],
    "请稍候再试。": ["Wait a moment and try again.","Bitte kurz warten und erneut versuchen.","Patientez un instant et réessayez.","しばらくしてからもう一度お試しください。","Espera un momento e inténtalo de nuevo.","Attendi un momento e riprova."],
    "先导出 TXT 备份": ["Export TXT backup","TXT-Sicherung exportieren","Exporter une copie TXT","先に TXT を書き出す","Exportar copia TXT","Esporta copia TXT"],
    "保存失败，字幕仍保留在本窗口。": ["Save failed. Captions are still in this window.","Speichern fehlgeschlagen. Die Untertitel sind noch in diesem Fenster.","Échec de l’enregistrement. Les sous-titres sont encore dans cette fenêtre.","保存に失敗しました。字幕はこの画面に残っています。","Error al guardar. Los subtítulos siguen en esta ventana.","Salvataggio non riuscito. I sottotitoli sono ancora in questa finestra."],
    "请重试或先导出备份。": ["Try again or export a backup first.","Erneut versuchen oder zuerst eine Sicherung exportieren.","Réessayez ou exportez d’abord une copie.","再試行するか、先にバックアップを書き出してください。","Reintenta o exporta primero una copia.","Riprova o esporta prima una copia."],
    "本次没有识别到语音，未生成记录。": ["No speech detected. No session was saved.","Keine Sprache erkannt. Keine Sitzung gespeichert.","Aucune voix détectée. Session non enregistrée.","音声を認識できなかったため履歴は保存されませんでした。","No se detectó voz. No se guardó la sesión.","Nessuna voce rilevata. Sessione non salvata."],
    "返回主窗口继续同传": ["Return to the main window to resume","Zum Fortsetzen zum Hauptfenster wechseln","Revenir à la fenêtre principale pour reprendre","メイン画面に戻って再開","Volver a la ventana principal para reanudar","Torna alla finestra principale per riprendere"],
    "已暂停 · 请在主窗口继续同传": ["Paused · Resume in the main window","Pausiert · Im Hauptfenster fortsetzen","En pause · Reprenez dans la fenêtre principale","一時停止中 · メイン画面で再開してください","En pausa · Reanuda en la ventana principal","In pausa · Riprendi nella finestra principale"],
    "正在聆听…": ["Listening…","Hört zu…","À l’écoute…","音声待機中…","Escuchando…","In ascolto…"],
    "当前环境不支持悬浮窗，请使用最新版桌面 Chrome。": ["Floating captions are unavailable. Use the latest desktop Chrome.","Schwebende Untertitel nicht verfügbar. Verwenden Sie die aktuelle Chrome-Desktopversion.","Sous-titres flottants indisponibles. Utilisez la dernière version de Chrome pour ordinateur.","フローティング字幕を利用できません。PC 版 Chrome を最新版に更新してください。","Los subtítulos flotantes no están disponibles. Usa la última versión de Chrome para ordenador.","Sottotitoli mobili non disponibili. Usa l’ultima versione desktop di Chrome."],
    "切换字幕模式": ["Change caption mode","Untertitelmodus ändern","Changer le mode des sous-titres","字幕の表示を変更","Cambiar modo de subtítulos","Cambia modalità sottotitoli"],
    "锁定控件": ["Lock controls","Steuerung sperren","Verrouiller les commandes","操作をロック","Bloquear controles","Blocca comandi"],
    "隐藏工具栏，点击字幕恢复": ["Hide toolbar. Click captions to restore.","Leiste ausblenden. Klicken Sie zum Einblenden auf die Untertitel.","Masquer la barre. Cliquez sur les sous-titres pour la réafficher.","ツールバーを隠す。字幕をクリックして再表示。","Ocultar barra. Pulsa los subtítulos para recuperarla.","Nascondi barra. Premi i sottotitoli per ripristinarla."],
    "无法打开悬浮窗，请在主窗口点击重试，并确认 Chrome 支持画中画。": ["Couldn’t open floating captions. Retry in the main window and check Chrome picture-in-picture support.","Schwebende Untertitel konnten nicht geöffnet werden. Versuchen Sie es im Hauptfenster erneut und prüfen Sie die Bild-in-Bild-Unterstützung in Chrome.","Impossible d’ouvrir les sous-titres flottants. Réessayez depuis la fenêtre principale et vérifiez la prise en charge de l’incrustation vidéo dans Chrome.","フローティング字幕を開けません。メイン画面で再試行し、Chrome がピクチャー イン ピクチャーに対応しているか確認してください。","No se pudieron abrir los subtítulos flotantes. Reintenta en la ventana principal y comprueba si Chrome admite imagen en imagen.","Impossibile aprire i sottotitoli mobili. Riprova dalla finestra principale e verifica il supporto Picture in picture in Chrome."],
    "本地存储空间不足。请先导出记录，清理空间后重试。": ["Local storage is full. Export your sessions and free space, then try again.","Lokaler Speicher voll. Exportieren Sie Ihre Sitzungen, schaffen Sie Platz und versuchen Sie es erneut.","Stockage local plein. Exportez vos sessions, libérez de l’espace et réessayez.","ローカルストレージが不足しています。履歴を書き出して空きを確保し、再試行してください。","El almacenamiento local está lleno. Exporta las sesiones, libera espacio e inténtalo de nuevo.","Archivio locale pieno. Esporta le sessioni, libera spazio e riprova."],
    "本机已阻止数据存储，请允许此应用保存本地数据。": ["Local storage is blocked. Allow this app to save data on the device.","Lokaler Speicher blockiert. Erlauben Sie dieser App, Daten lokal zu speichern.","Stockage local bloqué. Autorisez cette application à conserver les données sur cet appareil.","ローカル保存がブロックされています。アプリに端末への保存を許可してください。","Almacenamiento local bloqueado. Permite que la aplicación guarde datos en el dispositivo.","Archivio locale bloccato. Consenti all’app di salvare dati sul dispositivo."],
    "本地存储操作中断，请检查可用空间后重试。": ["Storage interrupted. Check free space and try again.","Speichervorgang unterbrochen. Prüfen Sie den freien Speicherplatz und versuchen Sie es erneut.","Stockage interrompu. Vérifiez l’espace disponible et réessayez.","保存が中断されました。空き容量を確認して再試行してください。","Almacenamiento interrumpido. Comprueba el espacio libre y vuelve a intentarlo.","Archiviazione interrotta. Controlla lo spazio disponibile e riprova."],
    "无法读写本地数据，请检查磁盘空间和浏览器权限后重试。": ["Cannot access local data. Check disk space and browser permissions, then try again.","Kein Zugriff auf lokale Daten. Prüfen Sie Speicherplatz und Browserberechtigungen und versuchen Sie es erneut.","Données locales inaccessibles. Vérifiez l’espace disque et les autorisations du navigateur, puis réessayez.","ローカルデータにアクセスできません。空き容量とブラウザの権限を確認して再試行してください。","No se puede acceder a los datos locales. Revisa el espacio en disco y los permisos del navegador y reintenta.","Dati locali inaccessibili. Controlla lo spazio su disco e i permessi del browser e riprova."],
    "当前窗口不支持安全存储，请从译澜启动器打开。": ["Secure storage is unavailable. Open the app from the LingoWave launcher.","Sicherer Speicher nicht verfügbar. Öffnen Sie die App mit dem LingoWave-Launcher.","Stockage sécurisé indisponible. Ouvrez l’application depuis le lanceur LingoWave.","安全な保存機能が使えません。LingoWave ランチャーから開いてください。","El almacenamiento seguro no está disponible. Abre la aplicación desde el lanzador de LingoWave.","Archivio sicuro non disponibile. Apri l’app dal programma di avvio di LingoWave."],
    "请关闭其他译澜窗口后重试。": ["Close other LingoWave windows and try again.","Schließen Sie andere LingoWave-Fenster und versuchen Sie es erneut.","Fermez les autres fenêtres LingoWave et réessayez.","他の LingoWave ウィンドウを閉じて再試行してください。","Cierra las demás ventanas de LingoWave y vuelve a intentarlo.","Chiudi le altre finestre di LingoWave e riprova."],
    "加密数据已损坏。": ["Encrypted data is damaged.","Verschlüsselte Daten beschädigt.","Données chiffrées endommagées.","暗号化データが破損しています。","Datos cifrados dañados.","Dati crittografati danneggiati."],
    "本地账号数据已损坏。": ["Local account data is damaged.","Lokale Kontodaten beschädigt.","Données du compte local endommagées.","ローカルアカウントのデータが破損しています。","Datos de la cuenta local dañados.","Dati dell’account locale danneggiati."],
    "登录已取消。": ["Sign-in canceled.","Anmeldung abgebrochen.","Connexion annulée.","ログインをキャンセルしました。","Inicio de sesión cancelado.","Accesso annullato."],
    "账号已切换，请刷新记录。": ["Account changed. Refresh history.","Konto gewechselt. Aktualisieren Sie den Verlauf.","Compte modifié. Actualisez l’historique.","アカウントが変わりました。履歴を更新してください。","La cuenta ha cambiado. Actualiza el historial.","Account cambiato. Aggiorna la cronologia."],
    "记录格式不完整，无法保存。": ["Session data is incomplete and cannot be saved.","Unvollständige Sitzungsdaten. Speichern nicht möglich.","Données incomplètes. Impossible d’enregistrer la session.","履歴に不足があるため保存できません。","Datos incompletos. No se puede guardar la sesión.","Dati incompleti. Impossibile salvare la sessione."],
    "记录格式有误，无法保存。": ["Invalid session format. Unable to save.","Ungültiges Sitzungsformat. Speichern nicht möglich.","Format de session invalide. Enregistrement impossible.","履歴の形式が正しくないため保存できません。","Formato incorrecto. No se puede guardar la sesión.","Formato sessione non valido. Salvataggio impossibile."],
    "无法识别此记录。": ["Unrecognized session.","Unbekannte Sitzung.","Session non reconnue.","この履歴を認識できません。","Sesión no reconocida.","Sessione non riconosciuta."],
    "请选择有效的导出格式。": ["Select a valid export format.","Wählen Sie ein gültiges Exportformat.","Choisissez un format d’export valide.","有効な書き出し形式を選んでください。","Selecciona un formato de exportación válido.","Scegli un formato di esportazione valido."],
    "操作已取消。": ["Action canceled.","Vorgang abgebrochen.","Opération annulée.","操作をキャンセルしました。","Acción cancelada.","Operazione annullata."],
    "当前浏览器不支持本机语音识别。请使用最新版桌面 Google Chrome，应用不会切换到云端识别。": ["On-device recognition is unavailable in this browser. Use the latest desktop Google Chrome. The app won’t switch to the cloud.","Dieser Browser unterstützt keine lokale Spracherkennung. Verwenden Sie die aktuelle Desktopversion von Google Chrome. Die App wechselt nicht in die Cloud.","Ce navigateur ne permet pas la reconnaissance locale. Utilisez la dernière version de Google Chrome pour ordinateur. L’application ne passera pas au cloud.","このブラウザは端末内の音声認識に対応していません。PC 版の最新の Google Chrome を使用してください。クラウド認識には切り替えません。","Este navegador no admite reconocimiento local. Usa la última versión de Google Chrome para ordenador. La aplicación no cambiará a la nube.","Il browser non supporta il riconoscimento locale. Usa l’ultima versione desktop di Google Chrome. L’app non passerà al cloud."],
    "本机无法识别所选语言。请更新 Chrome 或更换语言。": ["On-device recognition is unavailable for this language. Update Chrome or choose another language.","Lokale Erkennung für diese Sprache nicht verfügbar. Aktualisieren Sie Chrome oder wählen Sie eine andere Sprache.","Reconnaissance locale indisponible pour cette langue. Mettez Chrome à jour ou changez de langue.","この言語は端末で認識できません。Chrome を更新するか別の言語を選択してください。","El reconocimiento local no admite este idioma. Actualiza Chrome o elige otro idioma.","Riconoscimento locale non disponibile per questa lingua. Aggiorna Chrome o scegli un’altra lingua."],
    "当前 Chrome 不支持这组本机翻译语言。请更换语言。": ["Chrome cannot translate this pair on this device. Choose different languages.","Chrome kann dieses Sprachpaar lokal nicht übersetzen. Wählen Sie andere Sprachen.","Chrome ne peut pas traduire cette paire sur cet appareil. Choisissez d’autres langues.","この端末の Chrome ではこの組み合わせを翻訳できません。別の言語を選択してください。","Chrome no puede traducir este par en el dispositivo. Elige otros idiomas.","Chrome non può tradurre questa coppia sul dispositivo. Scegli altre lingue."],
    "当前设备无法同时运行两种语言的本机识别。请关闭其他语音识别任务，更新 Chrome 后重试。": ["This device cannot run both speech recognizers at once. Close other recognition tasks, update Chrome and try again.","Dieses Gerät kann nicht beide Sprachen gleichzeitig erkennen. Beenden Sie andere Spracherkennungen, aktualisieren Sie Chrome und versuchen Sie es erneut.","Cet appareil ne peut pas reconnaître les deux langues simultanément. Fermez les autres tâches de reconnaissance vocale, mettez Chrome à jour et réessayez.","この端末は 2 言語を同時に認識できません。他の音声認識を終了し、Chrome を更新して再試行してください。","El dispositivo no puede reconocer ambos idiomas a la vez. Cierra otras tareas de reconocimiento, actualiza Chrome y reintenta.","Il dispositivo non può riconoscere entrambe le lingue insieme. Chiudi le altre attività di riconoscimento vocale, aggiorna Chrome e riprova."],
    "当前设备无法同时识别两个声音来源，请尝试只用电脑声音或麦克风。": ["This device cannot process both audio sources at once. Try using only computer audio or the microphone.","Dieses Gerät unterstützt nicht beide Quellen gleichzeitig. Versuchen Sie es nur mit PC-Audio oder Mikrofon.","Cet appareil ne peut pas traiter les deux sources à la fois. Essayez le son du PC ou le micro seul.","この端末では 2 つの音声を同時に認識できません。PC の音声またはマイクのみをお試しください。","El dispositivo no admite ambas fuentes a la vez. Prueba solo el audio del PC o el micrófono.","Il dispositivo non supporta entrambe le sorgenti insieme. Prova solo l’audio del PC o il microfono."],
    "部分字幕未能翻译，已保留原文。": ["Some captions couldn’t be translated. Their originals were kept.","Einige Untertitel konnten nicht übersetzt werden. Die Originale bleiben erhalten.","Certains sous-titres n’ont pas pu être traduits. Les originaux sont conservés.","一部の字幕を翻訳できなかったため、原文を残しました。","No se pudieron traducir algunos subtítulos. Se conservaron los originales.","Alcuni sottotitoli non sono stati tradotti. Gli originali sono stati conservati."],
    "正在安装本机语音包，首次准备可能需要几分钟…": ["Installing local speech packs. First setup may take a few minutes…","Lokale Sprachpakete werden installiert. Dies kann einige Minuten dauern…","Installation des fichiers vocaux locaux. Cela peut prendre quelques minutes…","音声パックをインストール中です。初回は数分かかる場合があります…","Instalando paquetes de voz locales. La primera vez puede tardar unos minutos…","Installazione dei pacchetti vocali locali. La prima volta può richiedere qualche minuto…"],
    "语音包未安装完成。请检查网络、磁盘空间和下载许可后重试。": ["Speech pack installation incomplete. Check your connection, disk space and download permissions, then try again.","Sprachpaket unvollständig. Prüfen Sie Verbindung, Speicherplatz und Downloadberechtigungen und versuchen Sie es erneut.","Installation vocale incomplète. Vérifiez la connexion, l’espace disque et les autorisations de téléchargement, puis réessayez.","音声パックのインストールが未完了です。接続、空き容量、ダウンロード権限を確認して再試行してください。","Instalación de voz incompleta. Comprueba la conexión, el espacio y los permisos de descarga y reintenta.","Installazione vocale incompleta. Controlla rete, spazio su disco e permessi di download e riprova."],
    "正在准备本机翻译包…": ["Preparing local translation packs…","Lokale Übersetzungspakete werden vorbereitet…","Préparation de la traduction locale…","翻訳パックを準備中…","Preparando paquetes de traducción locales…","Preparazione dei pacchetti di traduzione locali…"],
    "翻译包下载进度": ["Downloading translation pack","Übersetzungspaket wird geladen","Téléchargement de la traduction","翻訳パックをダウンロード中","Descargando traducción","Download della traduzione"],
    "未获得分享许可。请重新选择标签页或整个屏幕，并勾选共享音频。": ["Sharing permission denied. Select a tab or the entire screen again and include audio.","Freigabe abgelehnt. Wählen Sie erneut einen Tab oder den ganzen Bildschirm mit Audio.","Partage refusé. Sélectionnez à nouveau un onglet ou l’écran entier et activez le son.","共有が許可されていません。タブまたは画面全体を選び直し、音声共有をオンにしてください。","Permiso denegado. Vuelve a seleccionar una pestaña o toda la pantalla e incluye el audio.","Condivisione negata. Seleziona di nuovo una scheda o lo schermo intero e includi l’audio."],
    "未获得麦克风许可。请在 Windows 和 Chrome 中允许麦克风访问后重试。": ["Microphone access denied. Allow it in Windows and Chrome, then try again.","Mikrofonzugriff verweigert. Erlauben Sie ihn in Windows und Chrome und versuchen Sie es erneut.","Accès au micro refusé. Autorisez-le dans Windows et Chrome, puis réessayez.","マイクの権限がありません。Windows と Chrome でマイクを許可して再試行してください。","Acceso al micrófono denegado. Permítelo en Windows y Chrome y vuelve a intentarlo.","Accesso al microfono negato. Consentilo in Windows e Chrome e riprova."],
    "请在应用窗口内点击按钮，重新选择声音来源。": ["Use the button in the app window to select the audio source again.","Wählen Sie die Audioquelle über die Schaltfläche im App-Fenster erneut aus.","Cliquez dans la fenêtre de l’application pour choisir à nouveau la source audio.","アプリ画面のボタンから音声ソースを選び直してください。","Pulsa el botón en la ventana de la aplicación y vuelve a elegir la fuente.","Premi il pulsante nella finestra dell’app per scegliere di nuovo la sorgente."],
    "请先停止当前的声音采集。": ["Stop the current audio capture first.","Beenden Sie zuerst die laufende Aufnahme.","Arrêtez d’abord la capture audio en cours.","現在の音声取り込みを停止してください。","Detén primero la captura de audio actual.","Interrompi prima l’acquisizione audio in corso."],
    "请选择两种语言。": ["Select two languages.","Wählen Sie zwei Sprachen.","Choisissez deux langues.","2 言語を選択してください。","Elige dos idiomas.","Scegli due lingue."],
    "正在检查本机语言支持…": ["Checking language support on this device…","Lokale Sprachunterstützung wird geprüft…","Vérification des langues disponibles sur cet appareil…","この端末の対応言語を確認中…","Comprobando idiomas en el dispositivo…","Verifica delle lingue sul dispositivo…"],
    "方向不可用。": ["is unavailable.","ist nicht verfügbar.","n’est pas disponible.","は利用できません。","no está disponible.","non è disponibile."],
    "两种语音及双向翻译已就绪。": ["Both languages and two-way translation are ready.","Beide Sprachen und Übersetzung in beide Richtungen sind bereit.","Les deux langues et la traduction dans les deux sens sont prêtes.","2 言語の音声認識と双方向翻訳の準備ができました。","Ambos idiomas y la traducción en ambos sentidos están listos.","Entrambe le lingue e la traduzione bidirezionale sono pronte."],
    "请再次点击准备语言，并允许 Chrome 下载所需的语言包。": ["Choose Prepare languages again and allow Chrome to download the required packs.","Wählen Sie erneut „Sprachen vorbereiten“ und erlauben Sie Chrome den Download.","Sélectionnez à nouveau « Préparer les langues » et autorisez Chrome à télécharger les fichiers requis.","もう一度「言語を準備」を押し、Chrome に必要なパックのダウンロードを許可してください。","Vuelve a pulsar «Preparar idiomas» y permite que Chrome descargue los paquetes necesarios.","Seleziona di nuovo «Prepara lingue» e autorizza Chrome a scaricare i pacchetti richiesti."],
    "Chrome 无法安装所选的本机语言包。请检查可用空间、网络限制或更换语言。": ["Chrome couldn’t install the selected packs. Check free space and network restrictions or choose other languages.","Chrome konnte die Pakete nicht installieren. Prüfen Sie Speicherplatz und Netzwerkeinschränkungen oder wählen Sie andere Sprachen.","Chrome n’a pas pu installer les fichiers. Vérifiez l’espace libre et les restrictions réseau, ou changez de langue.","Chrome が言語パックをインストールできません。空き容量とネットワーク制限を確認するか別の言語を選んでください。","Chrome no pudo instalar los paquetes. Revisa el espacio y las restricciones de red o elige otros idiomas.","Chrome non ha installato i pacchetti. Controlla lo spazio e le restrizioni di rete o cambia lingua."],
    "无法准备本机语言包。请检查网络、磁盘空间及 Chrome 版本后重试。": ["Unable to prepare language packs. Check your connection, disk space and Chrome version, then try again.","Sprachpakete nicht verfügbar. Prüfen Sie Verbindung, Speicherplatz und Chrome-Version und versuchen Sie es erneut.","Préparation des langues impossible. Vérifiez le réseau, l’espace disque et la version de Chrome, puis réessayez.","言語パックを準備できません。接続、空き容量、Chrome のバージョンを確認して再試行してください。","No se pudieron preparar los idiomas. Revisa la conexión, el espacio y la versión de Chrome y reintenta.","Impossibile preparare i pacchetti. Controlla la rete, lo spazio su disco e la versione di Chrome e riprova."],
    "已经在采集声音，请先停止。": ["Audio capture is already active. Stop it first.","Audioerfassung läuft bereits. Beenden Sie sie zuerst.","Capture audio déjà active. Arrêtez-la d’abord.","音声を取り込み中です。先に停止してください。","La captura de audio ya está activa. Detenla primero.","Acquisizione audio già attiva. Interrompila prima."],
    "请先准备语言。": ["Prepare languages first.","Bereiten Sie zuerst die Sprachen vor.","Préparez d’abord les langues.","先に言語を準備してください。","Prepara primero los idiomas.","Prepara prima le lingue."],
    "请选择声音来源。": ["Select an audio source.","Wählen Sie eine Audioquelle.","Choisissez une source audio.","音声ソースを選んでください。","Elige una fuente de audio.","Scegli una sorgente audio."],
    "没有可用的音频设备接口，请在桌面 Chrome 中打开应用。": ["Audio devices are unavailable. Open the app in desktop Chrome.","Audiogeräte nicht verfügbar. Öffnen Sie die App in der Chrome-Desktopversion.","Périphériques audio indisponibles. Ouvrez l’application dans Chrome pour ordinateur.","音声デバイスを使用できません。PC 版 Chrome でアプリを開いてください。","Dispositivos de audio no disponibles. Abre la aplicación en Chrome para ordenador.","Dispositivi audio non disponibili. Apri l’app in Chrome per computer."],
    "声音处理已暂停，请重新点击开始。": ["Audio paused. Select Start again.","Ton pausiert. Klicken Sie erneut auf Start.","Audio en pause. Relancez la session.","音声処理が一時停止しました。もう一度開始してください。","Audio en pausa. Vuelve a iniciar.","Audio in pausa. Avvia di nuovo."],
    "正在检测声音…": ["Testing audio…","Audio wird getestet…","Test audio…","音声をテスト中…","Probando audio…","Prova audio…"],
    "正在本机识别…": ["Recognizing speech locally…","Lokale Spracherkennung…","Reconnaissance vocale locale…","端末内で音声を認識中…","Reconociendo voz en el dispositivo…","Riconoscimento vocale locale…"],
    "无法启动本机音频处理，请检查权限和设备后重试。": ["Cannot start local audio. Check permissions and devices and try again.","Lokaler Audiostart fehlgeschlagen. Prüfen Sie Rechte und Geräte und versuchen Sie es erneut.","Impossible de lancer l’audio local. Vérifiez les autorisations et les périphériques, puis réessayez.","端末で音声処理を開始できません。権限とデバイスを確認して再試行してください。","No se puede iniciar el audio local. Revisa permisos y dispositivos y reintenta.","Impossibile avviare l’audio locale. Controlla permessi e dispositivi e riprova."],
    "请选择标签页或整个屏幕，并勾选共享音频。": ["Select a tab or the entire screen and include audio.","Wählen Sie einen Tab oder den ganzen Bildschirm und teilen Sie den Ton.","Sélectionnez un onglet ou l’écran entier et activez le partage du son.","タブまたは画面全体を選び、音声共有をオンにしてください。","Selecciona una pestaña o toda la pantalla e incluye el audio.","Seleziona una scheda o lo schermo intero e includi l’audio."],
    "请允许访问麦克风。": ["Allow microphone access.","Erlauben Sie den Mikrofonzugriff.","Autorisez l’accès au micro.","マイクへのアクセスを許可してください。","Permite el acceso al micrófono.","Consenti l’accesso al microfono."],
    "未收到共享音频。请重新选择整个屏幕或 Chrome 标签页，并勾选共享音频。": ["No shared audio received. Select the entire screen or a Chrome tab again and include audio.","Kein Ton empfangen. Wählen Sie erneut den ganzen Bildschirm oder einen Chrome-Tab und teilen Sie den Ton.","Aucun son reçu. Sélectionnez à nouveau l’écran entier ou un onglet Chrome et activez le son.","共有音声がありません。画面全体か Chrome タブを選び直し、音声共有をオンにしてください。","No se recibió audio. Selecciona de nuevo toda la pantalla o una pestaña de Chrome e incluye el audio.","Audio condiviso non ricevuto. Seleziona di nuovo lo schermo intero o una scheda di Chrome e includi l’audio."],
    "未收到麦克风声音。请检查设备和访问权限。": ["No microphone audio received. Check the device and permissions.","Kein Mikrofonton empfangen. Prüfen Sie Gerät und Berechtigungen.","Aucun son du micro. Vérifiez le périphérique et les autorisations.","マイク音声がありません。デバイスと権限を確認してください。","No se recibió audio del micrófono. Revisa el dispositivo y los permisos.","Nessun audio dal microfono. Controlla il dispositivo e i permessi."],
    "电脑声音共享已结束。请重新点击开始，并勾选共享音频。": ["Computer audio sharing ended. Start again and include audio.","PC-Audiofreigabe beendet. Starten Sie erneut und teilen Sie den Ton.","Partage du son du PC terminé. Relancez et activez le son.","PC の音声共有が終了しました。もう一度開始し、音声共有をオンにしてください。","Terminó el uso compartido del audio del PC. Vuelve a iniciar e incluye el audio.","Condivisione audio del PC terminata. Avvia di nuovo e includi l’audio."],
    "麦克风已断开。请检查设备后重新开始。": ["Microphone disconnected. Check the device and start again.","Mikrofon getrennt. Prüfen Sie das Gerät und starten Sie erneut.","Micro déconnecté. Vérifiez le périphérique et relancez.","マイクが切断されました。機器を確認して再開してください。","Micrófono desconectado. Comprueba el dispositivo y vuelve a iniciar.","Microfono disconnesso. Controlla il dispositivo e riavvia."],
    "音频轨道已停止，请重新开始。": ["Audio track stopped. Start again.","Audiospur gestoppt. Starten Sie erneut.","Piste audio arrêtée. Relancez.","音声トラックが停止しました。開始し直してください。","Pista de audio detenida. Vuelve a iniciar.","Traccia audio interrotta. Riavvia."],
    "音频输入已中断，请检查声音设备后重试。": ["Audio input interrupted. Check the device and try again.","Audioeingang unterbrochen. Prüfen Sie das Gerät und versuchen Sie es erneut.","Entrée audio interrompue. Vérifiez le périphérique et réessayez.","音声入力が途切れました。機器を確認し、再試行してください。","Entrada de audio interrumpida. Comprueba el dispositivo y reintenta.","Ingresso audio interrotto. Controlla il dispositivo e riprova."],
    "没有本机识别权限，请检查 Chrome 设置。": ["On-device recognition not permitted. Check Chrome settings.","Lokale Spracherkennung nicht erlaubt. Prüfen Sie die Chrome-Einstellungen.","Reconnaissance locale non autorisée. Vérifiez les paramètres de Chrome.","端末での音声認識が許可されていません。Chrome の設定を確認してください。","Reconocimiento local no autorizado. Revisa la configuración de Chrome.","Riconoscimento locale non autorizzato. Controlla le impostazioni di Chrome."],
    "本机语音识别受到限制，请检查 Chrome 设置或联系管理员。": ["On-device recognition is restricted. Check Chrome settings or contact your administrator.","Lokale Erkennung eingeschränkt. Prüfen Sie die Chrome-Einstellungen oder fragen Sie Ihre IT-Administration.","Reconnaissance locale limitée. Vérifiez les paramètres de Chrome ou contactez votre administrateur.","端末の音声認識が制限されています。Chrome の設定を確認するか管理者にお問い合わせください。","Reconocimiento local restringido. Revisa la configuración de Chrome o consulta al administrador.","Riconoscimento locale limitato. Controlla le impostazioni di Chrome o contatta l’amministratore."],
    "本机语音服务不可用，请检查已安装的语音包。本次不会切换到云端。": ["Local speech service unavailable. Check installed speech packs. This session won’t switch to the cloud.","Lokale Spracherkennung nicht verfügbar. Prüfen Sie die Sprachpakete. Die Sitzung wechselt nicht in die Cloud.","Service vocal local indisponible. Vérifiez les fichiers vocaux installés. Cette session ne passera pas au cloud.","端末の音声認識を利用できません。音声パックを確認してください。クラウドには切り替えません。","Servicio de voz local no disponible. Revisa los paquetes instalados. La sesión no pasará a la nube.","Servizio vocale locale non disponibile. Verifica i pacchetti installati. La sessione non passerà al cloud."],
    "无法从所选音轨启动本机识别，请更新 Chrome 并重新准备语言。": ["Cannot start recognition on this audio track. Update Chrome and prepare languages again.","Keine Erkennung auf dieser Audiospur möglich. Aktualisieren Sie Chrome und bereiten Sie die Sprachen erneut vor.","Reconnaissance impossible sur cette piste. Mettez Chrome à jour et préparez à nouveau les langues.","この音声トラックでは認識を開始できません。Chrome を更新し、再度言語を準備してください。","No se puede reconocer esta pista. Actualiza Chrome y vuelve a preparar los idiomas.","Riconoscimento non disponibile per questa traccia. Aggiorna Chrome e prepara di nuovo le lingue."],
    "翻译暂时跟不上说话速度，部分字幕仅保留原文。": ["Translation is lagging behind speech. Some captions show only the original.","Die Übersetzung kommt nicht nach. Einige Untertitel zeigen nur das Original.","La traduction prend du retard. Certains sous-titres affichent seulement l’original.","翻訳が音声に追いつかないため、一部の字幕は原文のみ表示します。","La traducción lleva retraso. Algunos subtítulos solo muestran el original.","La traduzione è in ritardo. Alcuni sottotitoli mostrano solo l’originale."],
    "空译文": ["Empty translation","Leere Übersetzung","Traduction vide","空の訳文","Traducción vacía","Traduzione vuota"],
    "电脑声音和麦克风": ["Computer audio and microphone","PC-Audio und Mikrofon","Son du PC et microphone","PC の音声とマイク","Audio del PC y micrófono","Audio del PC e microfono"],
    "有 {0} 条记录无法读取，原数据已保留。": ["Unreadable sessions: {0}. Original data retained.","Nicht lesbare Sitzungen: {0}. Originaldaten bleiben erhalten.","Sessions illisibles : {0}. Données d’origine conservées.","{0} 件の履歴を読み込めません。元データは保持されています。","Sesiones ilegibles: {0}. Se conservan los datos originales.","Sessioni illeggibili: {0}. Dati originali conservati."],
    "未检测到{0}，请检查设备和共享音频选项。": ["No signal from {0}. Check the device and audio sharing settings.","Kein Signal von {0}. Prüfen Sie das Gerät und die Audiofreigabe.","Aucun signal détecté ({0}). Vérifiez le périphérique et le partage audio.","{0}を検出できません。デバイスと音声共有の設定を確認してください。","No se detecta señal de {0}. Revisa el dispositivo y las opciones para compartir audio.","Nessun segnale da {0}. Controlla il dispositivo e la condivisione audio."],
    "锁定同传控件": ["Lock controls","Steuerung sperren","Verrouiller les commandes","操作をロック","Bloquear controles","Blocca comandi"],
    "解锁同传控件": ["Unlock controls","Steuerung entsperren","Déverrouiller les commandes","操作ロックを解除","Desbloquear controles","Sblocca comandi"],
    "锁定同传控件，窗口位置由 Chrome 标题栏控制": ["Lock controls. Move the window using the Chrome title bar.","Steuerung sperren. Das Fenster lässt sich über die Chrome-Titelleiste bewegen.","Verrouiller les commandes. Déplacez la fenêtre via la barre de titre Chrome.","操作をロックします。Chrome のタイトルバーで移動できます。","Bloquear controles. Mueve la ventana con la barra de título de Chrome.","Blocca comandi. Sposta la finestra dalla barra del titolo di Chrome."],
    "解锁同传控件，窗口位置由 Chrome 标题栏控制": ["Unlock controls. Move the window using the Chrome title bar.","Steuerung entsperren. Das Fenster lässt sich über die Chrome-Titelleiste bewegen.","Déverrouiller les commandes. Déplacez la fenêtre via la barre de titre Chrome.","操作ロックを解除します。Chrome のタイトルバーで移動できます。","Desbloquear controles. Mueve la ventana con la barra de título de Chrome.","Sblocca comandi. Sposta la finestra dalla barra del titolo di Chrome."],
    "未找到可用的{0}设备。请检查连接后重试。": ["No available device for {0}. Check the connection and try again.","Kein Gerät für {0} verfügbar. Prüfen Sie die Verbindung und versuchen Sie es erneut.","Aucun périphérique pour {0}. Vérifiez la connexion et réessayez.","利用可能なデバイスがありません（{0}）。接続を確認して再試行してください。","No hay dispositivos para {0}. Comprueba la conexión y vuelve a intentarlo.","Nessun dispositivo per {0}. Controlla la connessione e riprova."],
    "无法读取{0}。请检查设备、共享设置和应用权限后重试。": ["Cannot access {0}. Check devices, sharing settings and app permissions, then try again.","Kein Zugriff auf {0}. Prüfen Sie Geräte, Freigaben und Berechtigungen und versuchen Sie es erneut.","Source inaccessible ({0}). Vérifiez les périphériques, le partage et les autorisations, puis réessayez.","{0}にアクセスできません。機器、共有設定、アプリの権限を確認して再試行してください。","No se puede acceder a {0}. Revisa el dispositivo, las opciones de compartir y los permisos y reintenta.","Accesso a {0} non riuscito. Controlla dispositivi, condivisione e autorizzazioni e riprova."]
  };

  const storageKey = 'lingowave.locale.v2';
  const indexOf = code => Math.max(0, languages.findIndex(([key]) => key === code));
  let index = 0;
  try { index = indexOf(localStorage.getItem(storageKey)); } catch {}

  function label(key) {
    return index && Object.hasOwn(messages, key) ? messages[key][index - 1] : key;
  }

  // Expand only known app messages. Never substitute arbitrary substrings or process
  // session text, filenames, names, titles, account fields or password values.
  function t(key) {
    if (!index || typeof key !== 'string') return key;
    if (Object.hasOwn(messages, key)) return label(key);

    let m = /^有 (\d+) 条记录无法读取，原数据已保留。$/.exec(key);
    if (m) return label('有 {0} 条记录无法读取，原数据已保留。').replace('{0}', m[1]);
    m = /^翻译包下载进度 (\d+%)$/.exec(key);
    if (m) return label('翻译包下载进度') + ' ' + m[1];
    m = /^(未检测到|未找到可用的|无法读取)(电脑声音、麦克风|麦克风、电脑声音|电脑声音|麦克风)(，请检查设备和共享音频选项。|设备。请检查连接后重试。|。请检查设备、共享设置和应用权限后重试。)$/.exec(key);
    if (m) return label(m[1] + '{0}' + m[3]).replace('{0}', label(m[2].includes('、') ? '电脑声音和麦克风' : m[2]));
    m = /^([a-z]{2}-[A-Z]{2} → [a-z]{2}-[A-Z]{2}) 方向不可用。(.*)$/.exec(key);
    if (m) return m[1] + ' ' + label('方向不可用。') + ' ' + label(m[2]);
    m = /^(自动保存失败。|保存失败，字幕仍保留在本窗口。)(.*) (结束时可导出备份。|请重试或先导出备份。)$/.exec(key);
    if (m) return [m[1], m[2], m[3]].map(label).join(' ');
    if (/[·↔→]/.test(key)) {
      return key.split(/(\s*[·↔→]\s*)/).map(label).join('');
    }
    return key;
  }

  const attrs = ['title', 'placeholder', 'aria-label', 'aria-description', 'aria-valuetext', 'alt'];
  const excluded = '[translate="no"], script, style, svg, textarea, [contenteditable], ' +
    '.original, .translation, .record b, #org, #tr, #ui-language option';
  const documents = new Map();
  // Retain the source by node, not by translated string. Some strings share a
  // translation and change meaning when the UI changes state.
  const originals = new WeakMap();

  function localize(node, attr, value) {
    if (!value) return;
    const fields = originals.get(node);
    const previous = fields?.[attr];
    const source = previous?.output === value ? previous.source : value;
    if (!/[\u3400-\u9fff]/.test(source)) return;
    const key = source.trim();
    const rendered = t(key);
    const output = key === rendered ? source : source.replace(key, () => rendered);
    if (value === output) return;
    const data = fields || {};
    data[attr] = {source, output};
    if (!fields) originals.set(node, data);
    if (attr === 'text') node.data = output;
    else node.setAttribute(attr, output);
  }

  function render(node) {
    if (node.nodeType === 3) {
      localize(node, 'text', node.data);
      return;
    }
    if (node.nodeType !== 1 || node.matches(excluded)) return;
    // Session buttons use the user's title for both their accessible label and tooltip.
    if (node.hasAttributes() && !node.matches('button.record')) {
      for (const attr of attrs) localize(node, attr, node.getAttribute(attr));
    }
    for (const child of node.childNodes) render(child);
  }

  function refresh(doc, observer) {
    observer.disconnect();
    doc.documentElement.lang = languages[index][1];
    render(doc.documentElement);
    if (index) observer.observe(doc.documentElement, {
      childList: true, characterData: true, attributes: true, subtree: true,
      attributeFilter: [...attrs, 'translate']
    });
  }

  function watch(doc) {
    if (!doc || documents.has(doc)) return;
    const observer = new MutationObserver(records => {
      // Only visit changed UI fragments. High-frequency transcript mutations
      // never require a scan of the room or of the saved session list.
      for (const change of records) {
        const node = change.target;
        const el = node.nodeType === 1 ? node : node.parentElement;
        if (!el?.isConnected || el.closest(excluded)) continue;
        if (change.type === 'childList') {
          for (const child of change.addedNodes) if (child.parentNode === el) render(child);
        } else if (change.type === 'attributes' && change.attributeName !== 'translate') {
          if (!el.matches('button.record')) localize(el, change.attributeName, el.getAttribute(change.attributeName));
        } else render(node);
      }
    });
    documents.set(doc, observer);
    refresh(doc, observer);
    if (doc !== document) doc.defaultView?.addEventListener('pagehide', () => {
      observer.disconnect();
      documents.delete(doc);
    }, {once:true});
  }

  const api = Object.freeze({
    get lang() { return languages[index][0]; },
    get locale() { return languages[index][1]; },
    t, watch
  });
  window.LingoLocale = api;

  const picker = document.getElementById('ui-language');
  if (picker) {
    picker.replaceChildren(...languages.map(([value, lang, name]) => {
      const option = new Option(name, value);
      option.lang = lang;
      return option;
    }));
    picker.value = api.lang;
    picker.addEventListener('change', () => {
      index = indexOf(picker.value);
      picker.value = api.lang;
      try { localStorage.setItem(storageKey, api.lang); } catch {}
      for (const [doc, observer] of documents) refresh(doc, observer);
      window.dispatchEvent(new CustomEvent('lingo:locale', {detail:{lang:api.lang, locale:api.locale}}));
    });
  }
  watch(document);
})();

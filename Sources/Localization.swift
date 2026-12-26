import Foundation

/// Interface language only: menu, settings, capsule and messages. Recognition, correction rules and the
/// polish prompt never read it. To add a language, add a case here and a column to the table below.
enum AppLanguage: String, CaseIterable {
    case system, hans = "zh-Hans", hant = "zh-Hant", en, ja, es, fr, pt

    static let available = allCases.filter { $0 != .system }
    var ownName: String {
        switch self {
        case .system: return ""
        case .hans: return "简体中文"
        case .hant: return "繁體中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .es: return "Español"
        case .fr: return "Français"
        case .pt: return "Português (Brasil)"
        }
    }

    /// The best match for the user's system languages. English when none of them is available.
    func resolved(_ preferred: [String] = Locale.preferredLanguages) -> AppLanguage {
        guard self == .system else { return self }
        for tag in preferred {
            let language = Locale.Language(identifier: tag)
            switch language.languageCode?.identifier {
            case "zh": return language.script?.identifier == "Hant" || ["TW", "HK", "MO"].contains(language.region?.identifier) ? .hant : .hans
            case let code?: if let match = AppLanguage(rawValue: code), match != .system { return match }
            case nil: continue
            }
        }
        return .en
    }
}

enum L10n {
    static let key = "interfaceLanguage"
    private static let lock = NSLock()
    private static var active = AppLanguage.hans

    /// Read from the main thread and from the recognition queue. Never `.system`.
    static var current: AppLanguage {
        get { lock.withLock { active } }
        set { lock.withLock { active = newValue.resolved() } }
    }

    /// Before 1.6 the app was Chinese only. Those users keep it, new users follow the system.
    static func saved(_ defaults: UserDefaults) -> AppLanguage {
        if let saved = defaults.string(forKey: key), let language = AppLanguage(rawValue: saved) { return language }
        return defaults.bool(forKey: "welcomed") ? .hans : .system
    }

    /// Store the choice at launch, while a new user can still be told from an upgrade.
    static func restore(_ defaults: UserDefaults) -> AppLanguage {
        let language = saved(defaults)
        defaults.set(language.rawValue, forKey: key)
        return language
    }

    /// Simplified Chinese | Traditional Chinese | English | Japanese | Spanish | French | Portuguese (Brazil). The first column is the lookup key.
    static let table: [String: [String]] = {
        var result = [String: [String]]()
        for line in source.split(separator: "\n") {
            let columns = line.components(separatedBy: " | ")
            precondition(columns.count == available && result[columns[0]] == nil, "Bad translation: \(line)")
            result[columns[0]] = columns
        }
        return result
    }()
    private static let available = AppLanguage.available.count

    private static let source = """
通用 | 一般 | General | 一般 | General | Général | Geral
快捷键 | 快速鍵 | Shortcut | ショートカット | Atajo | Raccourci | Atalho
录音与识别 | 錄音與辨識 | Audio & Dictation | 録音と認識 | Audio y dictado | Audio et dictée | Áudio e ditado
文字处理 | 文字處理 | Text Processing | テキスト処理 | Tratamiento de texto | Traitement du texte | Tratamento de texto
应用模式 | App 模式 | App Modes | アプリ別モード | Modos por app | Modes par app | Modos por app
权限与帮助 | 權限與說明 | Access & Help | 権限とヘルプ | Acceso y ayuda | Accès et aide | Acesso e ajuda
日常 | 日常 | Daily | 日常 | Diario | Quotidien | Diário
AI 指令 | AI 指令 | AI Prompt | AI 指示 | Prompt IA | Prompt IA | Prompt IA
指令 | 指令 | Prompt | 指示 | Prompt | Prompt | Prompt
编程 | 程式 | Code | コード | Código | Code | Código
写作 | 寫作 | Writing | 文章 | Escritura | Rédaction | Escrita
原文 | 原文 | Raw | 原文 | Original | Brut | Original
轻度纠正同音词、口误和中文标点，保留聊天语气。 | 輕度修正同音字、口誤和中文標點，保留聊天語氣。 | Lightly fixes Chinese homophones, slips and punctuation. Keeps a chat tone. | 中国語の同音語、言い間違い、句読点を軽く直します。会話の口調は残します。 | Corrige levemente homófonos, deslices y puntuación del chino. Mantiene el tono de chat. | Corrige légèrement les homophones, les lapsus et la ponctuation du chinois. Garde le ton de la conversation. | Corrige de leve homófonos, deslizes e pontuação do chinês. Mantém o tom de conversa.
整理开头的语气词、连续指令和技术词，保留原意。 | 整理開頭的語助詞、連續指令和技術詞，保留原意。 | Tidies opening fillers, step-by-step requests and technical terms. Keeps the meaning. | 冒頭のつなぎ言葉、連続した指示、技術用語を整えます。意味は変えません。 | Ordena muletillas iniciales, instrucciones seguidas y términos técnicos. Mantiene el sentido. | Nettoie les hésitations du début, les consignes successives et les termes techniques. Garde le sens. | Organiza hesitações iniciais, instruções em sequência e termos técnicos. Mantém o sentido.
仅校正技术词和词库用语，保持标点和语气。 | 僅修正技術詞和詞庫用語，保持標點和語氣。 | Corrects only technical terms and your dictionary. Punctuation and tone stay. | 技術用語と辞書の語句だけを直します。句読点と口調はそのままです。 | Corrige solo términos técnicos y tu diccionario. No cambia la puntuación ni el tono. | Corrige uniquement les termes techniques et votre dictionnaire. Ponctuation et ton inchangés. | Corrige só termos técnicos e o seu dicionário. Pontuação e tom não mudam.
去除开头的语气词，规范中文标点并补全句末标点。 | 去除開頭的語助詞，統一中文標點並補上句末標點。 | Removes opening fillers and completes Chinese punctuation. | 冒頭のつなぎ言葉を取り除き、中国語の句読点を整えて文末を補います。 | Quita muletillas iniciales y completa la puntuación del chino. | Supprime les hésitations du début et complète la ponctuation du chinois. | Remove hesitações iniciais e completa a pontuação do chinês.
跳过词库和纠错，保持识别器输出的单行文字。 | 略過詞庫和修正，保持辨識器輸出的單行文字。 | Skips the dictionary and corrections. Keeps the recognized text on one line. | 辞書と修正を使わず、認識結果を 1 行のまま出力します。 | Omite el diccionario y las correcciones. Deja el texto reconocido en una línea. | Ignore le dictionnaire et les corrections. Garde le texte reconnu sur une ligne. | Ignora o dicionário e as correções. Mantém o texto reconhecido em uma linha.
请填写识别词和替换文字 | 請填寫辨識詞和取代文字 | Enter both the heard text and its replacement | 認識される語句と置き換え後の文字を入力してください | Escribe el texto oído y su reemplazo | Saisissez le texte entendu et son remplacement | Preencha o texto ouvido e a substituição
识别词限 100 字，替换文字限 300 字 | 辨識詞限 100 字，取代文字限 300 字 | Up to 100 characters heard and 300 in the replacement | 認識される語句は 100 文字、置き換え後は 300 文字までです | Hasta 100 caracteres para el texto oído y 300 para el reemplazo | 100 caractères maximum pour le texte entendu, 300 pour le remplacement | Até 100 caracteres no texto ouvido e 300 na substituição
词库已有这个识别词，请编辑原词条 | 詞庫已有這個辨識詞，請編輯原詞條 | This text is already in the dictionary. Edit that entry instead. | この語句は辞書にあります。元の項目を編集してください | Este texto ya está en el diccionario. Edita esa entrada. | Ce texte est déjà dans le dictionnaire. Modifiez cette entrée. | Este texto já está no dicionário. Edite essa entrada.
%.2f 秒 | %.2f 秒 | %.2f s | %.2f 秒 | %.2f s | %.2f s | %.2f s
%@（未找到） | %@（找不到） | %@ (not found) | %@（見つかりません） | %@ (no encontrado) | %@ (introuvable) | %@ (não encontrado)
Esc 取消 | Esc 取消 | Esc cancels | Esc で取消 | Esc cancela | Esc pour annuler | Esc cancela
从菜单取消 | 從選單取消 | cancel from the menu | メニューから取消 | cancela desde el menú | annuler depuis le menu | cancele pelo menu
Sayfall 设置 | Sayfall 設定 | Sayfall Settings | Sayfall 設定 | Ajustes de Sayfall | Réglages de Sayfall | Ajustes do Sayfall
Qwen 识别失败，请检查模型或切换至 Whisper | Qwen 辨識失敗，請檢查模型或切換至 Whisper | Qwen failed. Check the model or switch to Whisper | Qwen で認識できませんでした。モデルを確認するか Whisper に切り替えてください | Qwen ha fallado. Revisa el modelo o cambia a Whisper | Échec de Qwen. Vérifiez le modèle ou passez à Whisper | O Qwen falhou. Verifique o modelo ou mude para o Whisper
⚠︎ 设置存储异常，请检查 input.json | ⚠︎ 設定儲存異常，請檢查 input.json | ⚠︎ Settings not saved. Check input.json | ⚠︎ 設定を保存できません。input.json を確認してください | ⚠︎ Ajustes no guardados. Revisa input.json | ⚠︎ Réglages non enregistrés. Vérifiez input.json | ⚠︎ Ajustes não salvos. Verifique o input.json
⚠︎ 需要开启辅助功能… | ⚠︎ 需要開啟輔助使用… | ⚠︎ Turn On Accessibility… | ⚠︎ アクセシビリティをオンにする… | ⚠︎ Activar Accesibilidad… | ⚠︎ Activer Accessibilité… | ⚠︎ Ativar Acessibilidade…
⚠︎ 需要开启麦克风… | ⚠︎ 需要開啟麥克風… | ⚠︎ Turn On Microphone… | ⚠︎ マイクをオンにする… | ⚠︎ Activar el micrófono… | ⚠︎ Activer le micro… | ⚠︎ Ativar o microfone…
开始听写 | 開始聽寫 | Start Dictation | 音声入力を開始 | Iniciar dictado | Démarrer la dictée | Iniciar ditado
停止并识别 | 停止並辨識 | Stop and Transcribe | 停止して認識 | Detener y transcribir | Arrêter et transcrire | Parar e transcrever
正在识别… | 正在辨識… | Transcribing… | 認識中… | Transcribiendo… | Transcription… | Transcrevendo…
取消本次录音 | 取消這次錄音 | Cancel Recording | 録音を取り消す | Cancelar grabación | Annuler l’enregistrement | Cancelar gravação
复制上次结果 | 拷貝上次結果 | Copy Last Result | 前回の結果をコピー | Copiar último resultado | Copier le dernier résultat | Copiar último resultado
复制更早的结果（刚才没有识别出来） | 拷貝更早的結果（剛才沒有辨識出來） | Copy Earlier Result (Nothing New Recognized) | 以前の結果をコピー（今回は認識なし） | Copiar resultado anterior (no hay texto nuevo) | Copier un résultat antérieur (rien de nouveau) | Copiar resultado anterior (sem texto novo)
复制其他版本 | 拷貝其他版本 | Copy Other Version | 別の版をコピー | Copiar otra versión | Copier une autre version | Copiar outra versão
上次原文 | 上次原文 | Original Text | 認識した原文 | Texto original | Texte brut | Texto original
润色前的文字 | 潤飾前的文字 | Text Before Polishing | 校正前のテキスト | Texto antes de pulir | Texte avant retouche | Texto antes de refinar
输入模式 | 輸入模式 | Mode | 入力モード | Modo | Mode | Modo
按应用自动切换 | 依 App 自動切換 | Automatic by App | アプリに合わせて自動切り替え | Automático según la app | Automatique selon l’app | Automático conforme o app
自动 | 自動 | Auto | 自動 | Automático | Auto | Automático
智能润色 | 智慧潤飾 | Polish Text | 文章の校正 | Pulir texto | Retoucher le texte | Refinar texto
上次听写 | 上次聽寫 | Last dictation | 前回の音声入力 | Último dictado | Dernière dictée | Último ditado
设置… | 設定… | Settings… | 設定… | Ajustes… | Réglages… | Ajustes…
退出 Sayfall | 結束 Sayfall | Quit Sayfall | Sayfall を終了 | Salir de Sayfall | Quitter Sayfall | Encerrar Sayfall
编辑 | 編輯 | Edit | 編集 | Editar | Modifier | Editar
撤销 | 還原 | Undo | 取り消す | Deshacer | Annuler | Desfazer
重做 | 重做 | Redo | やり直す | Rehacer | Rétablir | Refazer
剪切 | 剪下 | Cut | カット | Cortar | Couper | Cortar
复制 | 拷貝 | Copy | コピー | Copiar | Copier | Copiar
粘贴 | 貼上 | Paste | ペースト | Pegar | Coller | Colar
全选 | 全選 | Select All | すべてを選択 | Seleccionar todo | Tout sélectionner | Selecionar Tudo
本地语音输入 | 本機語音輸入 | Local voice input | ローカル音声入力 | Entrada de voz local | Saisie vocale locale | Entrada de voz local
菜单栏的听写按钮 | 選單列的聽寫按鈕 | the menu bar button | メニューバーのボタン | el botón de la barra de menús | le bouton de la barre des menus | o botão da barra de menus
菜单 | 選單 | Menu | メニュー | Menú | Menu | Menu
空格 | 空白鍵 | Space | スペース | Espacio | Espace | Espaço
回车 | Return | Return | Return | Retorno | Retour | Retorno
首选快捷键已被占用，当前为 %@ | 偏好的快速鍵已被佔用，目前為 %@ | Your shortcut is in use by another app. Now using %@ | ほかのアプリが希望のショートカットを使用中です。現在は %@ です | Otra app usa tu atajo. Ahora es %@ | Votre raccourci est déjà utilisé. Raccourci actuel : %@ | Outro app usa o seu atalho. Agora é %@
听写已就绪 | 聽寫已就緒 | Ready | 準備完了 | Listo | Prêt | Pronto
无法注册此组合，请换一个快捷键。 | 無法註冊此組合，請換一個快速鍵。 | This combination is not available. Try another one. | この組み合わせは使えません。別のキーを選んでください。 | Esta combinación no está disponible. Prueba otra. | Cette combinaison n’est pas disponible. Essayez-en une autre. | Esta combinação não está disponível. Tente outra.
已选择“%@”模式 · 终端保持原文 | 已選擇「%@」模式 · 終端機保持原文 | Mode set to %@ · Terminals stay raw | 「%@」モードにしました · ターミナルは常に原文 | Modo %@ · Los terminales mantienen el texto original | Mode %@ · Les terminaux restent en texte brut | Modo %@ · Terminais mantêm o texto original
已恢复按应用切换 | 已恢復依 App 切換 | Mode follows the app again | アプリに合わせた切り替えに戻しました | El modo vuelve a depender de la app | Le mode suit de nouveau l’app | O modo volta a seguir o app
已复制 | 已拷貝 | Copied | コピーしました | Copiado | Copié | Copiado
已复制原文 | 已拷貝原文 | Original text copied | 原文をコピーしました | Texto original copiado | Texte brut copié | Texto original copiado
已复制润色前的文字 | 已拷貝潤飾前的文字 | Text before polishing copied | 校正前のテキストをコピーしました | Copiado el texto sin pulir | Texte avant retouche copié | Texto antes de refinar copiado
复制失败 | 拷貝失敗 | Copy failed | コピーできませんでした | No se pudo copiar | Échec de la copie | Não foi possível copiar
密码框中已停用听写 | 密碼欄位中已停用聽寫 | Dictation is off in password fields | パスワード欄では音声入力を使えません | El dictado no funciona en campos de contraseña | Dictée désactivée dans les champs de mot de passe | O ditado não funciona em campos de senha
录音 | 錄音 | Recording | 録音 | Grabación | Enregistrement | Gravação
单次最长录音 | 單次最長錄音 | Longest recording | 1 回の最長録音時間 | Duración máxima | Durée maximale | Duração máxima
录音时其他声音 | 錄音時其他聲音 | Other sound while recording | 録音中のほかの音 | Otros sonidos al grabar | Autres sons pendant l’enregistrement | Outros sons ao gravar
不改变 | 不改變 | No change | 変更しない | Sin cambios | Aucun changement | Não alterar
降低 | 降低 | Lower | 下げる | Bajar | Baisser | Diminuir
静音 | 靜音 | Mute | 消音 | Silenciar | Couper | Silenciar
当前输出设备不能由系统调节音量，这项设置暂时不起作用。 | 目前的輸出裝置無法由系統調整音量，這項設定暫時不起作用。 | The system cannot change the volume of the current output device, so this has no effect for now. | 現在の出力装置はシステムから音量を変更できないため、この設定は今は機能しません。 | El sistema no puede cambiar el volumen del dispositivo de salida actual, así que esto no tiene efecto por ahora. | Le système ne peut pas régler le volume de l’appareil de sortie actuel. Ce réglage est sans effet pour l’instant. | O sistema não pode alterar o volume do dispositivo de saída atual, então isto não tem efeito por enquanto.
录音时把系统音量降到原来的五分之一，结束后恢复。通话和会议的声音也会变小。 | 錄音時把系統音量降到原來的五分之一，結束後恢復。通話和會議的聲音也會變小。 | Lowers the system volume to a fifth while recording and restores it afterwards. Calls and meetings get quieter too. | 録音中はシステムの音量を 5 分の 1 に下げ、終わると元に戻します。通話や会議の音も小さくなります。 | Baja el volumen del sistema a una quinta parte mientras grabas y luego lo restaura. Las llamadas y reuniones también suenan más bajo. | Baisse le volume du système à un cinquième pendant l’enregistrement, puis le rétablit. Les appels et réunions sont aussi moins forts. | Diminui o volume do sistema para um quinto durante a gravação e depois o restaura. Chamadas e reuniões também ficam mais baixas.
录音时关闭系统声音，结束后恢复。通话和会议的声音也会听不到。 | 錄音時關閉系統聲音，結束後恢復。通話和會議的聲音也會聽不到。 | Mutes the system while recording and restores the sound afterwards. You will not hear calls and meetings either. | 録音中はシステムの音を消し、終わると元に戻します。通話や会議の音も聞こえなくなります。 | Silencia el sistema mientras grabas y luego restaura el sonido. Tampoco oirás llamadas ni reuniones. | Coupe le son du système pendant l’enregistrement, puis le rétablit. Vous n’entendrez pas non plus les appels et réunions. | Silencia o sistema durante a gravação e depois restaura o som. Você também não ouvirá chamadas nem reuniões.
%@ 分钟 | %@ 分鐘 | %@ minutes | %@ 分 | %@ minutos | %@ minutes | %@ minutos
最后 30 秒显示剩余时间，到时自动停止并识别。 | 最後 30 秒顯示剩餘時間，時間到會自動停止並辨識。 | The last 30 seconds show the time left. Then recording stops and is recognized. | 最後の 30 秒は残り時間を表示し、時間になると自動で停止して認識します。 | Los últimos 30 segundos muestran el tiempo restante. Después la grabación se detiene y se reconoce. | Les 30 dernières secondes affichent le temps restant. L’enregistrement s’arrête ensuite et est reconnu. | Os últimos 30 segundos mostram o tempo restante. Depois a gravação para e é reconhecida.
录音越长，等待越久。5 分钟的录音可能要等十几秒，超过 600 字时不做智能润色。 | 錄音越長，等待越久。5 分鐘的錄音可能要等十幾秒，超過 600 字時不做智慧潤飾。 | Longer recordings take longer to recognize. Five minutes may take 10 to 20 seconds. Text over 600 characters is not polished. | 録音が長いほど待ち時間も長くなります。5 分の録音では十数秒かかることがあります。600 文字を超えると校正は行いません。 | Cuanto más larga es la grabación, más tarda. Cinco minutos pueden tardar de 10 a 20 segundos. Los textos de más de 600 caracteres no se pulen. | Plus l’enregistrement est long, plus l’attente l’est aussi. Cinq minutes peuvent demander 10 à 20 secondes. Au-delà de 600 caractères, le texte n’est pas retouché. | Quanto mais longa a gravação, maior a espera. Cinco minutos podem levar de 10 a 20 segundos. Textos com mais de 600 caracteres não são refinados.
录音越长，等待越久。5 分钟的录音可能要等十几秒，超过 600 字时不做智能润色。长录音建议使用 Qwen3-ASR。 | 錄音越長，等待越久。5 分鐘的錄音可能要等十幾秒，超過 600 字時不做智慧潤飾。長錄音建議使用 Qwen3-ASR。 | Longer recordings take longer to recognize. Five minutes may take 10 to 20 seconds. Text over 600 characters is not polished. Qwen3-ASR is recommended for long recordings. | 録音が長いほど待ち時間も長くなります。5 分の録音では十数秒かかることがあります。600 文字を超えると校正は行いません。長い録音には Qwen3-ASR をおすすめします。 | Cuanto más larga es la grabación, más tarda. Cinco minutos pueden tardar de 10 a 20 segundos. Los textos de más de 600 caracteres no se pulen. Para grabaciones largas se recomienda Qwen3-ASR. | Plus l’enregistrement est long, plus l’attente l’est aussi. Cinq minutes peuvent demander 10 à 20 secondes. Au-delà de 600 caractères, le texte n’est pas retouché. Qwen3-ASR est recommandé pour les longs enregistrements. | Quanto mais longa a gravação, maior a espera. Cinco minutos podem levar de 10 a 20 segundos. Textos com mais de 600 caracteres não são refinados. Para gravações longas, recomenda-se o Qwen3-ASR.
时间到，正在本机识别… | 時間到，正在本機辨識… | Time is up. Recognizing… | 時間になりました。認識中… | Tiempo agotado. Reconociendo… | Temps écoulé. Reconnaissance… | Tempo esgotado. Reconhecendo…
录音中断，正在识别已录下的部分… | 錄音中斷，正在辨識已錄下的部分… | Recording interrupted. Recognizing what was recorded… | 録音が中断されました。録音済みの部分を認識中… | Grabación interrumpida. Reconociendo lo grabado… | Enregistrement interrompu. Reconnaissance du début… | Gravação interrompida. Reconhecendo o que foi gravado…
录音中断，已复制录到的部分，请按 ⌘V | 錄音中斷，已拷貝錄到的部分，請按 ⌘V | Recording interrupted. Partial text copied, press ⌘V | 録音が中断されました。途中までをコピー済みです。⌘V でペースト | Grabación interrumpida. Texto parcial copiado, pulsa ⌘V | Enregistrement interrompu. Texte partiel copié, appuyez sur ⌘V | Gravação interrompida. Texto parcial copiado, pressione ⌘V
录音已中断，这段没有识别，请检查麦克风后重说 | 錄音已中斷，這段沒有辨識，請檢查麥克風後重說 | Recording interrupted, nothing recognized. Check the microphone | 録音が中断され、認識できませんでした。マイクを確認してください | Grabación interrumpida, sin texto. Revisa el micrófono | Enregistrement interrompu, aucun texte. Vérifiez le micro | Gravação interrompida, sem texto. Verifique o microfone
松开后输入 | 放開後輸入 | release to insert | 離すと入力 | suelta para insertar | relâchez pour insérer | solte para inserir
再按 %@ 结束 | 再按 %@ 結束 | press %@ again to finish | %@ をもう一度押すと終了 | pulsa %@ para terminar | appuyez sur %@ pour finir | pressione %@ para terminar
未找到输入框，将尝试粘贴 | 找不到輸入框，將嘗試貼上 | No text field. Will try to paste | 入力欄がありません。ペーストを試します | Sin campo de texto. Se intentará pegar | Aucun champ de texte. Collage tenté à la fin | Nenhum campo de texto. Vamos tentar colar
未找到输入框，结束后需手动粘贴 | 找不到輸入框，結束後需手動貼上 | No text field. Paste when done | 入力欄がありません。終了後にペーストしてください | Sin campo de texto. Pega al terminar | Aucun champ de texte. Collez à la fin | Nenhum campo de texto. Cole ao terminar
已取消录音 | 已取消錄音 | Recording canceled | 録音を取り消しました | Grabación cancelada | Enregistrement annulé | Gravação cancelada
正在本机识别… | 正在本機辨識… | Transcribing on this Mac… | この Mac で認識中… | Transcribiendo en este Mac… | Transcription sur ce Mac… | Transcrevendo neste Mac…
正在本机润色… | 正在本機潤飾… | Polishing on this Mac… | この Mac で校正中… | Puliendo en este Mac… | Retouche sur ce Mac… | Refinando neste Mac…
识别不完整，未粘贴，请从菜单复制上次结果 | 辨識不完整，未貼上，請從選單拷貝上次結果 | Incomplete, not pasted. Copy it from the menu | 認識が不完全なためペーストしていません。メニューからコピーしてください | Incompleto, sin pegar. Cópialo desde el menú | Incomplet, non collé. Copiez-le depuis le menu | Incompleto, não colado. Copie pelo menu
已保留润色前文字 | 已保留潤飾前文字 | Kept the unpolished text | 校正前のテキストを使用 | Se mantuvo el texto sin pulir | Texte non retouché conservé | Texto sem refinar mantido
已发送粘贴 | 已送出貼上 | Paste sent | ペーストを送信しました | Pegado enviado | Collage envoyé | Colagem enviada
没出现？按 ⌘V | 沒出現？按 ⌘V | Not there? Press ⌘V | 出ないときは ⌘V | ¿No aparece? Pulsa ⌘V | Rien ? Faites ⌘V | Não apareceu? Pressione ⌘V
已复制，请按 ⌘V 粘贴 | 已拷貝，請按 ⌘V 貼上 | Copied. Press ⌘V to paste | コピーしました。⌘V でペーストしてください | Copiado. Pulsa ⌘V para pegar | Copié. Appuyez sur ⌘V pour coller | Copiado. Pressione ⌘V para colar
复制失败，请从菜单重试 | 拷貝失敗，請從選單重試 | Copy failed. Try again from the menu | コピーできませんでした。メニューからやり直してください | No se pudo copiar. Prueba desde el menú | Échec de la copie. Réessayez depuis le menu | Não foi possível copiar. Tente pelo menu
输入位置变了，已复制，请按 ⌘V 粘贴 | 輸入位置變了，已拷貝，請按 ⌘V 貼上 | The input changed. Copied, press ⌘V to paste | 入力位置が変わりました。コピー済みです。⌘V でペーストしてください | El campo cambió. Copiado, pulsa ⌘V para pegar | Le champ a changé. Copié, appuyez sur ⌘V | O campo mudou. Copiado, pressione ⌘V para colar
剪贴板已改变，请从菜单复制上次结果 | 剪貼簿已改變，請從選單拷貝上次結果 | Clipboard changed. Copy the last result from the menu | クリップボードが変わりました。メニューから前回の結果をコピーしてください | El portapapeles cambió. Copia el último resultado desde el menú | Presse-papiers modifié. Copiez le dernier résultat depuis le menu | A área de transferência mudou. Copie o último resultado pelo menu
内置麦克风 | 內建麥克風 | Built-in microphone | 内蔵マイク | Micrófono integrado | Micro intégré | Microfone integrado
听写 | 聽寫 | Dictation | 音声入力 | Dictado | Dictée | Ditado
拖动可移动，双击恢复自动位置 | 拖移可移動，按兩下恢復自動位置 | Drag to move. Double-click for the automatic position. | ドラッグで移動、ダブルクリックで自動の位置に戻ります | Arrastra para mover. Haz doble clic para volver a la posición automática. | Faites glisser pour déplacer. Double-cliquez pour revenir à la position automatique. | Arraste para mover. Clique duas vezes para voltar à posição automática.
仅规则 | 僅規則 | Rules only | ルールのみ | Solo reglas | Règles seules | Só regras
已润色 | 已潤飾 | Polished | 校正済み | Pulido | Retouché | Refinado
无需修改 | 無需修改 | No change needed | 変更の必要なし | Sin cambios necesarios | Aucun changement nécessaire | Nenhuma mudança necessária
未通过校对检查，已回退 | 未通過校對檢查，已還原 | Rejected by the safety check | 安全確認を通らず、元に戻しました | Rechazado por la comprobación de seguridad | Rejeté par le contrôle de sécurité | Recusado pela verificação de segurança
模型不可用 | 模型無法使用 | Model unavailable | モデルを使用できません | Modelo no disponible | Modèle indisponible | Modelo indisponível
文本过长 | 文字過長 | Text too long | テキストが長すぎます | Texto demasiado largo | Texte trop long | Texto longo demais
润色未完成 | 潤飾未完成 | Polishing did not finish | 校正が完了しませんでした | No se terminó de pulir | Retouche non terminée | O refinamento não terminou
这个模式不使用润色 | 這個模式不使用潤飾 | This mode is never polished | このモードでは校正しません | Este modo nunca se pule | Ce mode n’est jamais retouché | Este modo nunca é refinado
至少 5 个字才会润色 | 至少 5 個字才會潤飾 | Needs at least 5 characters | 校正には 5 文字以上必要です | Se necesitan al menos 5 caracteres | Il faut au moins 5 caractères | São necessários pelo menos 5 caracteres
规则预览 · 文字不保存 | 規則預覽 · 文字不儲存 | Rules only · Text is not saved | ルールのみ · テキストは保存しません | Solo reglas · El texto no se guarda | Règles seules · Texte non enregistré | Só regras · O texto não é salvo
听写时未开启润色，可在此试用 | 聽寫時未開啟潤飾，可在此試用 | Off for dictation. You can try it here | 音声入力ではオフです。ここで試せます | Desactivado al dictar. Puedes probarlo aquí | Désactivé pour la dictée. Essayez ici | Desativado no ditado. Teste aqui
听写时未开启 | 聽寫時未開啟 | off for dictation | 音声入力ではオフ | desactivado al dictar | désactivé pour la dictée | desativado no ditado
未找到麦克风，请在“录音与识别”中重选 | 找不到麥克風，請在「錄音與辨識」中重選 | Microphone not found. Choose one in Audio & Dictation | マイクが見つかりません。「録音と認識」で選び直してください | Micrófono no encontrado. Elige uno en «Audio y dictado» | Micro introuvable. Choisissez-en un dans « Audio et dictée » | Microfone não encontrado. Escolha um em “Áudio e ditado”
无法使用所选麦克风，请重选 | 無法使用所選麥克風，請重選 | Cannot use this microphone. Choose another | このマイクは使えません。選び直してください | No se puede usar este micrófono. Elige otro | Ce micro est inutilisable. Choisissez-en un autre | Não é possível usar este microfone. Escolha outro
请检查系统声音设置中的输入设备 | 請檢查系統聲音設定中的輸入裝置 | Check the input device in Sound settings | サウンド設定の入力デバイスを確認してください | Revisa el dispositivo de entrada en los ajustes de Sonido | Vérifiez le périphérique d’entrée dans les réglages Son | Verifique o dispositivo de entrada nos ajustes de Som
麦克风启动失败，请检查输入设备 | 麥克風啟動失敗，請檢查輸入裝置 | The microphone did not start. Check the input device | マイクを開始できません。入力デバイスを確認してください | El micrófono no se inició. Revisa el dispositivo de entrada | Le micro n’a pas démarré. Vérifiez le périphérique d’entrée | O microfone não iniciou. Verifique o dispositivo de entrada
输入设备已变化，请重新选择麦克风 | 輸入裝置已變更，請重新選擇麥克風 | The input device changed. Choose the microphone again | 入力デバイスが変わりました。マイクを選び直してください | El dispositivo de entrada cambió. Elige el micrófono de nuevo | Le périphérique d’entrée a changé. Choisissez de nouveau le micro | O dispositivo de entrada mudou. Escolha o microfone de novo
录音太短，请重试 | 錄音太短，請再試一次 | Too short. Try again | 録音が短すぎます。もう一度お試しください | Demasiado corto. Inténtalo de nuevo | Trop court. Réessayez | Curto demais. Tente de novo
无法转换录音格式 | 無法轉換錄音格式 | Cannot convert the recording format | 録音形式を変換できません | No se puede convertir el formato de la grabación | Impossible de convertir le format d’enregistrement | Não é possível converter o formato da gravação
录音转换失败 | 錄音轉換失敗 | Could not convert the recording | 録音の変換に失敗しました | No se pudo convertir la grabación | Échec de la conversion de l’enregistrement | Não foi possível converter a gravação
没有听清，这次没有文字，请再说一次 | 沒有聽清楚，這次沒有文字，請再說一次 | Nothing recognized, no text this time. Please try again | 聞き取れず、今回の文字はありません。もう一度お話しください | No se reconoció nada, no hay texto nuevo. Inténtalo de nuevo | Rien n’a été reconnu, pas de nouveau texte. Réessayez | Nada foi reconhecido, sem texto novo. Tente de novo
无法载入本地模型 | 無法載入本機模型 | Cannot load the local model | ローカルモデルを読み込めません | No se puede cargar el modelo local | Impossible de charger le modèle local | Não é possível carregar o modelo local
本地识别失败，请重试 | 本機辨識失敗，請再試一次 | Recognition failed. Try again | 認識に失敗しました。もう一度お試しください | Falló el reconocimiento. Inténtalo de nuevo | Échec de la reconnaissance. Réessayez | O reconhecimento falhou. Tente de novo
本地润色失败 | 本機潤飾失敗 | Polishing failed | 校正に失敗しました | No se pudo pulir el texto | Échec de la retouche | Não foi possível refinar o texto
界面语言 | 介面語言 | App language | 表示言語 | Idioma de la app | Langue de l’app | Idioma do app
跟随系统 | 跟隨系統 | System | システムに合わせる | Idioma del sistema | Langue du système | Idioma do sistema
只改变菜单、设置和浮窗的文字，不影响听写。 | 只改變選單、設定和浮動視窗的文字，不影響聽寫。 | Changes the menu, settings and floating window. Dictation is not affected. | メニュー、設定、フローティングウインドウの表示だけが変わります。音声入力には影響しません。 | Cambia el menú, los ajustes y la ventana flotante. No afecta al dictado. | Modifie le menu, les réglages et la fenêtre flottante, sans effet sur la dictée. | Muda o menu, os ajustes e a janela flutuante. Não afeta o ditado.
启动 | 啟動 | Startup | 起動 | Inicio | Démarrage | Inicialização
登录时启动 Sayfall | 登入時啟動 Sayfall | Open Sayfall at login | ログイン時に Sayfall を起動 | Abrir Sayfall al iniciar sesión | Lancer Sayfall à l’ouverture de session | Abrir o Sayfall ao iniciar sessão
登录后在菜单栏待机，仅在开始听写或测试麦克风时采集音频。 | 登入後在選單列待命，僅在開始聽寫或測試麥克風時收音。 | Waits in the menu bar. The microphone is on only while you dictate or test it. | メニューバーで待機します。マイクは音声入力とテストの間だけ使用します。 | Espera en la barra de menús. El micrófono solo se usa al dictar o al probarlo. | Reste dans la barre des menus et n’utilise le micro que pendant une dictée ou un test. | Fica na barra de menus. O microfone só é usado ao ditar ou testar.
等待系统批准，请在“登录项”中允许 Sayfall。 | 等待系統批准，請在「登入項目」中允許 Sayfall。 | Waiting for approval. Allow Sayfall in Login Items. | システムの承認待ちです。「ログイン項目」で Sayfall を許可してください。 | Pendiente de aprobación. Permite Sayfall en los ítems de inicio. | En attente d’autorisation. Autorisez Sayfall dans les éléments d’ouverture. | Aguardando aprovação. Permita o Sayfall nos Itens de Início.
无法更改登录项，请检查应用安装位置与系统设置。 | 無法更改登入項目，請檢查 App 安裝位置與系統設定。 | Cannot change the login item. Check where the app is installed and System Settings. | ログイン項目を変更できません。アプリの場所とシステム設定を確認してください。 | No se puede cambiar el ítem de inicio. Revisa la ubicación de la app y los Ajustes del Sistema. | Impossible de modifier l’élément d’ouverture. Vérifiez l’emplacement de l’app et les Réglages Système. | Não é possível alterar o item de início. Verifique o local do app e os Ajustes do Sistema.
打开系统登录项设置… | 打開系統登入項目設定… | Open Login Items Settings… | ログイン項目の設定を開く… | Abrir ajustes de ítems de inicio… | Ouvrir les réglages des éléments d’ouverture… | Abrir ajustes de Itens de Início…
本地处理 | 本機處理 | On This Mac | この Mac で処理 | En este Mac | Sur ce Mac | Neste Mac
语音识别和文字润色均在这台 Mac 上运行。录音不写入磁盘。 | 語音辨識和文字潤飾均在這台 Mac 上執行。錄音不會寫入磁碟。 | Speech recognition and polishing run on this Mac. Recordings are never written to disk. | 音声認識と文章の校正はこの Mac 上で行います。録音はディスクに保存しません。 | El reconocimiento y el pulido se ejecutan en este Mac. Las grabaciones no se guardan en el disco. | La reconnaissance et la retouche s’exécutent sur ce Mac. L’audio n’est jamais écrit sur le disque. | O reconhecimento e o refinamento são feitos neste Mac. As gravações nunca são salvas no disco.
自动粘贴会临时使用剪贴板。请在发送或执行命令前核对文字。 | 自動貼上會暫時使用剪貼簿。送出或執行指令前請核對文字。 | Automatic paste briefly uses the clipboard. Check the text before you send it or run a command. | 自動ペーストは一時的にクリップボードを使います。送信や実行の前に内容を確認してください。 | El pegado automático usa el portapapeles un momento. Revisa el texto antes de enviarlo o ejecutar un comando. | Le collage automatique utilise brièvement le presse-papiers. Relisez le texte avant de l’envoyer ou d’exécuter une commande. | A colagem automática usa a área de transferência por um instante. Confira o texto antes de enviar ou executar um comando.
全局快捷键 | 全域快速鍵 | Global Shortcut | グローバルショートカット | Atajo global | Raccourci global | Atalho global
听写快捷键 | 聽寫快速鍵 | Dictation shortcut | 音声入力のショートカット | Atajo de dictado | Raccourci de dictée | Atalho de ditado
请按组合键… | 請按組合鍵… | Press the keys… | キーを押してください… | Pulsa las teclas… | Appuyez sur les touches… | Pressione as teclas…
未注册 | 未註冊 | Not set | 未設定 | Sin definir | Non défini | Não definido
取消录制 | 取消錄製 | Cancel | 取り消す | Cancelar | Annuler | Cancelar
重新录制 | 重新錄製 | Change | 変更 | Cambiar | Modifier | Alterar
恢复默认 | 恢復預設 | Restore Default | デフォルトに戻す | Restablecer | Rétablir par défaut | Restaurar padrão
按 Esc 放弃。建议使用两个修饰键加字母或空格。 | 按 Esc 放棄。建議使用兩個修飾鍵加字母或空白鍵。 | Press Esc to stop. Two modifier keys plus a letter or Space work best. | Esc で中止します。修飾キー 2 つと文字またはスペースの組み合わせがおすすめです。 | Pulsa Esc para salir. Lo mejor son dos teclas modificadoras más una letra o Espacio. | Appuyez sur Esc pour arrêter. Préférez deux touches de modification et une lettre ou Espace. | Pressione Esc para sair. O ideal são duas teclas modificadoras mais uma letra ou Espaço.
录音期间按 Esc 取消，不会提交本次内容。 | 錄音期間按 Esc 取消，不會送出這次內容。 | Press Esc while recording to cancel. Nothing is inserted. | 録音中に Esc を押すと取り消します。何も入力されません。 | Pulsa Esc al grabar para cancelar. No se inserta nada. | Appuyez sur Esc pendant l’enregistrement pour annuler. Rien n’est inséré. | Pressione Esc ao gravar para cancelar. Nada é inserido.
请选择包含 ⌃、⌥ 或 ⌘ 的组合，保留 Esc 和 ⌘V。 | 請選擇包含 ⌃、⌥ 或 ⌘ 的組合，保留 Esc 和 ⌘V。 | Include ⌃, ⌥ or ⌘. Esc and ⌘V are reserved. | ⌃、⌥、⌘ のいずれかを含めてください。Esc と ⌘V は使えません。 | Incluye ⌃, ⌥ o ⌘. Esc y ⌘V están reservados. | Incluez ⌃, ⌥ ou ⌘. Esc et ⌘V sont réservés. | Inclua ⌃, ⌥ ou ⌘. Esc e ⌘V são reservados.
录音方式 | 錄音方式 | Recording | 録音方法 | Grabación | Enregistrement | Gravação
触发方式 | 觸發方式 | Trigger | 操作方法 | Activación | Déclenchement | Acionamento
经典模式 | 經典模式 | Classic | クラシック | Clásico | Classique | Clássico
智能模式 | 智慧模式 | Smart | スマート | Inteligente | Intelligent | Inteligente
按住说话，松开后识别。轻点一次不会输入文字。 | 按住說話，放開後辨識。輕按一下不會輸入文字。 | Hold to talk and release to transcribe. A quick tap inserts nothing. | 押している間に話し、離すと認識します。軽く押しただけでは入力されません。 | Mantén pulsado para hablar y suelta para transcribir. Un toque breve no inserta nada. | Maintenez pour parler, relâchez pour transcrire. Un appui bref n’insère rien. | Segure para falar e solte para transcrever. Um toque rápido não insere nada.
双击进入持续录音 | 按兩下進入持續錄音 | Double-press to keep recording | 2 回押しで録音を続ける | Pulsar dos veces para seguir grabando | Appuyer deux fois pour continuer l’enregistrement | Pressionar duas vezes para continuar gravando
快速按两次，松手后继续录音。再按一次结束。 | 快速按兩次，放開後繼續錄音。再按一次結束。 | Press twice quickly and let go. Press once more to finish. | すばやく 2 回押すと、手を離しても録音が続きます。もう一度押すと終了します。 | Pulsa dos veces rápido y suelta. Pulsa otra vez para terminar. | Appuyez deux fois rapidement et relâchez. Appuyez encore une fois pour finir. | Pressione duas vezes rápido e solte. Pressione mais uma vez para terminar.
按一次开始录音，再按一次停止并识别。 | 按一次開始錄音，再按一次停止並辨識。 | Press once to start and again to stop and transcribe. | 1 回押すと録音を始め、もう一度押すと停止して認識します。 | Pulsa una vez para empezar y otra para detener y transcribir. | Appuyez une fois pour commencer, une autre pour arrêter et transcrire. | Pressione uma vez para começar e outra para parar e transcrever.
听写结束后可以更改快捷键。 | 聽寫結束後可以更改快速鍵。 | You can change the shortcut after this dictation. | この音声入力が終わるとショートカットを変更できます。 | Podrás cambiar el atajo cuando termine este dictado. | Vous pourrez modifier le raccourci après cette dictée. | Você pode alterar o atalho depois deste ditado.
麦克风 | 麥克風 | Microphone | マイク | Micrófono | Micro | Microfone
输入设备 | 輸入裝置 | Input device | 入力デバイス | Dispositivo de entrada | Périphérique d’entrée | Dispositivo de entrada
跟随系统默认 | 跟隨系統預設 | System default | システムのデフォルト | Predeterminado del sistema | Réglage du système | Padrão do sistema
已选设备未连接 | 所選裝置未連接 | Selected device not connected | 選択したデバイスは接続されていません | Dispositivo elegido no conectado | Périphérique choisi non connecté | Dispositivo escolhido não conectado
当前系统输入 | 目前系統輸入 | Current system input | 現在のシステム入力 | Entrada actual del sistema | Entrée actuelle du système | Entrada atual do sistema
只影响 Sayfall，不更改其他应用的音频设置。 | 只影響 Sayfall，不更改其他 App 的音訊設定。 | Applies to Sayfall only. Other apps keep their audio settings. | Sayfall だけに適用され、ほかのアプリの設定は変わりません。 | Solo afecta a Sayfall, no al audio de otras apps. | Concerne uniquement Sayfall, pas les autres apps. | Vale só para o Sayfall, não para outros apps.
测试输入 | 測試輸入 | Test | 入力テスト | Prueba | Test | Teste
输入电平 | 輸入音量 | Input level | 入力レベル | Nivel de entrada | Niveau d’entrée | Nível de entrada
停止测试 | 停止測試 | Stop Test | テストを停止 | Detener prueba | Arrêter le test | Parar teste
测试麦克风 | 測試麥克風 | Test Microphone | マイクをテスト | Probar micrófono | Tester le micro | Testar microfone
测试期间仅显示电平，不识别、不粘贴。离开此页或关闭窗口即停止。 | 測試期間僅顯示音量，不辨識、不貼上。離開此頁或關閉視窗即停止。 | Shows the level only. Nothing is transcribed or pasted. Stops when you leave this page. | レベルだけを表示します。認識やペーストは行いません。このページを離れると停止します。 | Solo muestra el nivel. No transcribe ni pega nada. Se detiene al salir de esta página. | Affiche seulement le niveau. Rien n’est transcrit ni collé. S’arrête si vous quittez cette page. | Mostra só o nível. Nada é transcrito nem colado. Para ao sair desta página.
请先在“权限与帮助”中开启麦克风。 | 請先在「權限與說明」中開啟麥克風。 | Turn on the microphone in Access & Help first. | 先に「権限とヘルプ」でマイクをオンにしてください。 | Primero activa el micrófono en «Acceso y ayuda». | Activez d’abord le micro dans « Accès et aide ». | Primeiro ative o microfone em “Acesso e ajuda”.
前往“权限与帮助” | 前往「權限與說明」 | Go to Access & Help | 「権限とヘルプ」へ | Ir a «Acceso y ayuda» | Aller à « Accès et aide » | Ir para “Acesso e ajuda”
输入设备已断开或更改，请重新选择。 | 輸入裝置已中斷或變更，請重新選擇。 | The input device was disconnected or changed. Choose it again. | 入力デバイスが切断または変更されました。選び直してください。 | El dispositivo de entrada se desconectó o cambió. Elígelo de nuevo. | Le périphérique d’entrée a été déconnecté ou modifié. Choisissez-le de nouveau. | O dispositivo de entrada foi desconectado ou mudou. Escolha de novo.
识别 | 辨識 | Recognition | 認識 | Reconocimiento | Reconnaissance | Reconhecimento
识别模型 | 辨識模型 | Model | 認識モデル | Modelo | Modèle | Modelo
识别语言 | 辨識語言 | Spoken language | 話す言語 | Idioma hablado | Langue parlée | Idioma falado
自动检测 | 自動偵測 | Detect automatically | 自動検出 | Detección automática | Détection automatique | Detecção automática
简体中文 | 簡體中文 | Simplified Chinese | 中国語（簡体字） | Chino simplificado | Chinois simplifié | Chinês simplificado
中文统一输出为简体，其他语言保持原样。使用 Whisper 时可以指定语言。 | 中文統一輸出為簡體，其他語言保持原樣。使用 Whisper 時可以指定語言。 | Chinese is written in Simplified characters. Other languages stay as they are. With Whisper you can choose the language. | 中国語は簡体字で出力し、ほかの言語はそのまま出力します。Whisper では言語を選べます。 | El chino se escribe en caracteres simplificados. Los demás idiomas no cambian. Con Whisper puedes elegir el idioma. | Le chinois est écrit en caractères simplifiés. Les autres langues restent inchangées. Avec Whisper, vous pouvez choisir la langue. | O chinês é escrito em caracteres simplificados. Os outros idiomas não mudam. Com o Whisper, você pode escolher o idioma.
模型文件 | 模型檔案 | Model files | モデルファイル | Archivos de modelos | Fichiers des modèles | Arquivos de modelos
版本 %@ | 版本 %@ | Version %@ | バージョン %@ | Versión %@ | Version %@ | Versão %@
开发版 | 開發版 | development | 開発版 | desarrollo | développement | desenvolvimento
权限 | 權限 | Permissions | 権限 | Permisos | Autorisations | Permissões
用于听写和麦克风测试。 | 用於聽寫和麥克風測試。 | For dictation and the microphone test. | 音声入力とマイクのテストに使います。 | Para el dictado y la prueba del micrófono. | Pour la dictée et le test du micro. | Para o ditado e o teste do microfone.
辅助功能 | 輔助使用 | Accessibility | アクセシビリティ | Accesibilidad | Accessibilité | Acessibilidade
用于自动粘贴。未开启时请手动按 ⌘V。 | 用於自動貼上。未開啟時請手動按 ⌘V。 | For automatic paste. Without it, press ⌘V yourself. | 自動ペーストに使います。オフの場合は ⌘V を押してください。 | Para pegar automáticamente. Sin ella, pulsa ⌘V. | Pour coller automatiquement. Sinon, appuyez sur ⌘V. | Para colar automaticamente. Sem ela, pressione ⌘V.
更新后仍显示未开启时，请在系统设置的列表中移除 Sayfall，再用“+”重新添加。 | 更新後仍顯示未開啟時，請在系統設定的列表中移除 Sayfall，再用「+」重新加入。 | Still off after an update? Remove Sayfall from the list in System Settings, then add it again with “+”. | アップデート後もオフと表示される場合は、システム設定のリストから Sayfall を削除し、「+」で追加し直してください。 | ¿Sigue desactivado tras actualizar? Quita Sayfall de la lista en Ajustes del Sistema y añádelo de nuevo con «+». | Toujours désactivé après une mise à jour ? Retirez Sayfall de la liste dans Réglages Système, puis ajoutez-le de nouveau avec « + ». | Continua desativado após atualizar? Remova o Sayfall da lista nos Ajustes do Sistema e adicione de novo com “+”.
列表里没有 Sayfall？ | 列表裡沒有 Sayfall？ | Sayfall not in the list? | リストに Sayfall がない場合 | ¿Sayfall no está en la lista? | Sayfall absent de la liste ? | O Sayfall não está na lista?
在访达中显示 | 在 Finder 中顯示 | Show in Finder | Finder に表示 | Mostrar en el Finder | Afficher dans le Finder | Mostrar no Finder
怎么用 | 使用方式 | How to Use | 使い方 | Cómo se usa | Mode d’emploi | Como usar
点进输入框，按住 %@ 说话，松开后输入。 | 點進輸入框，按住 %@ 說話，放開後輸入。 | Click into a text field, hold %@ while you talk, then release. | 入力欄をクリックし、%@ を押しながら話して、離すと入力されます。 | Haz clic en un campo de texto, mantén %@ mientras hablas y suelta. | Cliquez dans un champ de texte, maintenez %@ en parlant, puis relâchez. | Clique em um campo de texto, segure %@ enquanto fala e solte.
点进输入框，按 %@ 开始说话，再按一次填入文字。 | 點進輸入框，按 %@ 開始說話，再按一次填入文字。 | Click into a text field and press %@ to talk. Press again to insert the text. | 入力欄をクリックし、%@ を押して話します。もう一度押すと入力されます。 | Haz clic en un campo de texto y pulsa %@ para hablar. Pulsa otra vez para insertar el texto. | Cliquez dans un champ de texte et appuyez sur %@ pour parler. Appuyez de nouveau pour insérer le texte. | Clique em um campo de texto e pressione %@ para falar. Pressione de novo para inserir o texto.
不会自动按回车。浮窗可以拖动，双击恢复自动位置。 | 不會自動按 Return。浮動視窗可以拖移，按兩下恢復自動位置。 | Return is never pressed for you. Drag the floating window to move it, double-click to reset it. | Return キーは自動で押しません。フローティングウインドウはドラッグで移動、ダブルクリックで元に戻ります。 | Nunca se pulsa Retorno por ti. Arrastra la ventana flotante para moverla, haz doble clic para restablecerla. | La touche Retour n’est jamais actionnée. Faites glisser la fenêtre flottante pour la déplacer, double-cliquez pour la replacer. | A tecla Retorno nunca é pressionada por você. Arraste a janela flutuante para mover, clique duas vezes para restaurar.
已开启 | 已開啟 | On | オン | Activado | Activé | Ativado
开启… | 開啟… | Turn On… | オンにする… | Activar… | Activer… | Ativar…
开启%@ | 開啟%@ | Turn on %@ | %@をオンにする | Activar %@ | Activer %@ | Ativar %@
需要开启权限 | 需要開啟權限 | permission needed | 権限が必要です | falta un permiso | autorisation requise | falta uma permissão
设置仅本次生效，无法保存到 input.json | 設定僅這次生效，無法儲存到 input.json | Settings apply until you quit. Cannot save input.json | 設定は終了するまで有効です。input.json に保存できません | Los ajustes duran hasta que salgas. No se puede guardar input.json | Réglages valables jusqu’à la fermeture. Impossible d’enregistrer input.json | Os ajustes valem até você encerrar. Não é possível salvar o input.json
input.json 无法读取，已保留原文件。本次修改不会保存。 | 無法讀取 input.json，已保留原檔案。這次修改不會儲存。 | Cannot read input.json. The file was kept and changes are not saved. | input.json を読み込めません。元のファイルは残し、変更は保存しません。 | No se puede leer input.json. El archivo se conserva y los cambios no se guardan. | Impossible de lire input.json. Le fichier est conservé et les modifications ne sont pas enregistrées. | Não é possível ler o input.json. O arquivo foi mantido e as mudanças não são salvas.
编辑词条 | 編輯詞條 | Edit Entry | 項目を編集 | Editar entrada | Modifier l’entrée | Editar entrada
添加词条 | 加入詞條 | Add Entry | 項目を追加 | Añadir entrada | Ajouter une entrée | Adicionar entrada
识别到的文字 | 辨識到的文字 | Heard text | 認識される語句 | Texto oído | Texte entendu | Texto ouvido
例如，麦克布克 | 例如，麥克布克 | For example, mac book | 例：マックブック | Por ejemplo, mac book | Par exemple, mac book | Por exemplo, mac book
替换为 | 取代為 | Replace with | 置き換え後 | Reemplazar por | Remplacer par | Substituir por
例如，MacBook | 例如，MacBook | For example, MacBook | 例：MacBook | Por ejemplo, MacBook | Par exemple, MacBook | Por exemplo, MacBook
英文匹配忽略大小写，替换时保留你填写的格式。 | 英文比對忽略大小寫，取代時保留你填寫的格式。 | English matches any case. The replacement is used exactly as typed. | 英語は大文字と小文字を区別しません。置き換え後は入力したとおりに使います。 | En inglés no se distinguen mayúsculas. El reemplazo se usa tal como lo escribes. | En anglais, la casse est ignorée. Le remplacement est utilisé tel quel. | Em inglês, maiúsculas não fazem diferença. A substituição é usada como digitada.
启用 | 啟用 | Enabled | 有効 | Activada | Activée | Ativada
取消 | 取消 | Cancel | キャンセル | Cancelar | Annuler | Cancelar
保存 | 儲存 | Save | 保存 | Guardar | Enregistrer | Salvar
更多词库操作 | 更多詞庫操作 | More dictionary actions | 辞書のその他の操作 | Más acciones del diccionario | Autres actions du dictionnaire | Mais ações do dicionário
批量添加… | 批次加入… | Add Several… | まとめて追加… | Añadir varias… | Ajouter plusieurs… | Adicionar várias…
从文件导入… | 從檔案匯入… | Import from File… | ファイルから読み込む… | Importar de un archivo… | Importer un fichier… | Importar de um arquivo…
导出词库… | 匯出詞庫… | Export Dictionary… | 辞書を書き出す… | Exportar diccionario… | Exporter le dictionnaire… | Exportar dicionário…
批量添加 | 批次加入 | Add Several | まとめて追加 | Añadir varias | Ajouter plusieurs entrées | Adicionar várias
每行一条，先写识别到的文字，再写替换为什么，中间用逗号或 Tab 隔开。也可以从表格里复制两列粘贴过来。 | 每行一條，先寫辨識到的文字，再寫取代為什麼，中間用逗號或 Tab 隔開。也可以從表格裡拷貝兩欄貼過來。 | One entry per line: the heard text, then its replacement, separated by a comma or a tab. You can also paste two columns from a spreadsheet. | 1 行に 1 項目。認識される語句、置き換え後の順に、コンマかタブで区切ります。表計算ソフトの 2 列を貼り付けることもできます。 | Una entrada por línea: el texto oído y su reemplazo, separados por una coma o un tabulador. También puedes pegar dos columnas de una hoja de cálculo. | Une entrée par ligne : le texte entendu, puis son remplacement, séparés par une virgule ou une tabulation. Vous pouvez aussi coller deux colonnes d’un tableur. | Uma entrada por linha: o texto ouvido e a substituição, separados por vírgula ou tabulação. Você também pode colar duas colunas de uma planilha.
共 %@ 条 | 共 %@ 條 | Total: %@ | 合計 %@ 件 | Total: %@ | Total : %@ | Total: %@
下一步 | 下一步 | Next | 次へ | Siguiente | Suivant | Avançar
确认要添加的词条 | 確認要加入的詞條 | Review the Entries | 追加する項目の確認 | Revisa las entradas | Vérifier les entrées | Revise as entradas
新增 %@ · 写法不同 %@ · 已有 %@ · 无法添加 %@ | 新增 %@ · 寫法不同 %@ · 已有 %@ · 無法加入 %@ | New: %@ · Different: %@ · Already there: %@ · Not usable: %@ | 新規 %@ · 内容が異なる %@ · 登録済み %@ · 追加不可 %@ | Nuevas: %@ · Distintas: %@ · Ya incluidas: %@ · No válidas: %@ | Nouvelles : %@ · Différentes : %@ · Déjà présentes : %@ · Inutilisables : %@ | Novas: %@ · Diferentes: %@ · Já existentes: %@ · Inválidas: %@
新增 | 新增 | New | 新規 | Nuevas | Nouvelles | Novas
还有 %@ 条 | 還有 %@ 條 | %@ more | ほか %@ 件 | %@ más | %@ de plus | Mais %@
无法添加 | 無法加入 | Not Usable | 追加できない項目 | No válidas | Inutilisables | Inválidas
第 %@ 行：%@ | 第 %@ 行：%@ | Line %@: %@ | %@ 行目：%@ | Línea %@: %@ | Ligne %@ : %@ | Linha %@: %@
与第 %@ 行的识别词重复 | 與第 %@ 行的辨識詞重複 | Same heard text as line %@ | %@ 行目と認識される語句が同じです | Mismo texto oído que en la línea %@ | Même texte entendu qu’à la ligne %@ | Mesmo texto ouvido da linha %@
没有需要添加的词条。 | 沒有需要加入的詞條。 | There is nothing to add. | 追加する項目はありません。 | No hay nada que añadir. | Il n’y a rien à ajouter. | Não há nada para adicionar.
词库最多 %@ 条，这次会超出 %@ 条。请先减少词条。 | 詞庫最多 %@ 條，這次會超出 %@ 條。請先減少詞條。 | The dictionary holds up to %@ entries. This is %@ too many. | 辞書に登録できるのは %@ 件までです。%@ 件超えています。 | El diccionario admite hasta %@ entradas. Sobran %@. | Le dictionnaire contient au maximum %@ entrées. Il y en a %@ de trop. | O dicionário aceita até %@ entradas. Há %@ a mais.
词库最多 %@ 条，请先删除一些词条。 | 詞庫最多 %@ 條，請先刪除一些詞條。 | The dictionary holds up to %@ entries. Delete some first. | 辞書に登録できるのは %@ 件までです。先にいくつか削除してください。 | El diccionario admite hasta %@ entradas. Elimina algunas primero. | Le dictionnaire contient au maximum %@ entrées. Supprimez-en d’abord. | O dicionário aceita até %@ entradas. Exclua algumas primeiro.
返回修改 | 返回修改 | Back | 戻る | Atrás | Retour | Voltar
添加 %@ 条 | 加入 %@ 條 | Add %@ | %@ 件を追加 | Añadir %@ | Ajouter %@ | Adicionar %@
替换 %@ 条 | 取代 %@ 條 | Replace %@ | %@ 件を置き換え | Reemplazar %@ | Remplacer %@ | Substituir %@
添加 %@ 条，替换 %@ 条 | 加入 %@ 條，取代 %@ 條 | Add %@, Replace %@ | %@ 件を追加、%@ 件を置き換え | Añadir %@, reemplazar %@ | Ajouter %@, remplacer %@ | Adicionar %@, substituir %@
已添加 %@ 条，替换 %@ 条。 | 已加入 %@ 條，取代 %@ 條。 | Added: %@. Replaced: %@. | %@ 件を追加し、%@ 件を置き換えました。 | Añadidas: %@. Reemplazadas: %@. | Ajoutées : %@. Remplacées : %@. | Adicionadas: %@. Substituídas: %@.
已有不同写法 | 已有不同寫法 | Already There, but Different | 登録済みで内容が異なる項目 | Ya incluidas, pero distintas | Déjà présentes, mais différentes | Já existentes, mas diferentes
全部替换 | 全部取代 | Replace All | すべて置き換え | Reemplazar todas | Tout remplacer | Substituir todas
默认保留现在的。勾选后，用新的替换。 | 預設保留現在的。勾選後，用新的取代。 | The current entry stays unless you check it. | チェックしない限り、今の内容を残します。 | Se conserva la entrada actual si no la marcas. | L’entrée actuelle est conservée si vous ne la cochez pas. | A entrada atual é mantida se você não a marcar.
选择 CSV 或纯文本文件 | 選擇 CSV 或純文字檔案 | Choose a CSV or plain text file | CSV またはテキストファイルを選択 | Elige un archivo CSV o de texto | Choisissez un fichier CSV ou texte | Escolha um arquivo CSV ou de texto
文件太大，请选择不超过 8 MB 的文件。 | 檔案太大，請選擇不超過 8 MB 的檔案。 | The file is too large. Choose one up to 8 MB. | ファイルが大きすぎます。8 MB 以下のファイルを選択してください。 | El archivo es demasiado grande. Elige uno de hasta 8 MB. | Le fichier est trop volumineux. Choisissez-en un de 8 Mo maximum. | O arquivo é grande demais. Escolha um de até 8 MB.
无法读取这个文件，请选择 CSV 或纯文本文件。 | 無法讀取這個檔案，請選擇 CSV 或純文字檔案。 | This file cannot be read. Choose a CSV or plain text file. | このファイルは読み込めません。CSV またはテキストファイルを選択してください。 | No se puede leer el archivo. Elige uno CSV o de texto. | Impossible de lire ce fichier. Choisissez un fichier CSV ou texte. | Não é possível ler este arquivo. Escolha um CSV ou de texto.
文件没有加密。词库里有人名等私人内容时，请妥善保管。 | 檔案沒有加密。詞庫裡有人名等私人內容時，請妥善保管。 | The file is not encrypted. Keep it safe if it holds names or other private text. | ファイルは暗号化されません。人名などの個人的な内容を含む場合は、取り扱いにご注意ください。 | El archivo no está cifrado. Guárdalo bien si contiene nombres u otros datos privados. | Le fichier n’est pas chiffré. Conservez-le avec soin s’il contient des noms ou d’autres données privées. | O arquivo não é criptografado. Guarde-o com cuidado se tiver nomes ou outros dados privados.
无法保存到这个位置，请换一个文件夹。 | 無法儲存到這個位置，請換一個檔案夾。 | The file cannot be saved here. Choose another folder. | この場所には保存できません。別のフォルダを選択してください。 | No se puede guardar aquí. Elige otra carpeta. | Impossible d’enregistrer ici. Choisissez un autre dossier. | Não é possível salvar aqui. Escolha outra pasta.
显示更多 | 顯示更多 | Show More | さらに表示 | Mostrar más | Afficher plus | Mostrar mais
启用词库 | 啟用詞庫 | Use dictionary | 辞書を使う | Usar diccionario | Utiliser le dictionnaire | Usar dicionário
查找词条 | 尋找詞條 | Find entry | 項目を検索 | Buscar entrada | Rechercher | Buscar entrada
长词优先，用户词条优先于内置纠错。原文模式跳过全部替换。 | 長詞優先，使用者詞條優先於內建修正。原文模式略過全部取代。 | Longer entries win, and yours come before built-in corrections. Raw mode replaces nothing. | 長い語句を優先し、辞書は内蔵の修正より先に使います。原文モードでは置き換えません。 | Primero las entradas más largas, y las tuyas antes que las correcciones integradas. El modo Original no reemplaza nada. | Les entrées longues d’abord, et les vôtres avant les corrections intégrées. Le mode Brut ne remplace rien. | Primeiro as entradas mais longas, e as suas antes das correções integradas. O modo Original não substitui nada.
启用此词条 | 啟用此詞條 | Use this entry | この項目を使う | Usar esta entrada | Utiliser cette entrée | Usar esta entrada
删除词条 | 刪除詞條 | Delete entry | 項目を削除 | Eliminar entrada | Supprimer l’entrée | Apagar entrada
添加第一个词条 | 加入第一個詞條 | Add your first entry | 最初の項目を追加 | Añade tu primera entrada | Ajoutez votre première entrée | Adicione a primeira entrada
没有匹配的词条 | 沒有符合的詞條 | No matching entries | 一致する項目がありません | Ninguna entrada coincide | Aucune entrée correspondante | Nenhuma entrada encontrada
删除词条“%@”？ | 刪除詞條「%@」？ | Delete “%@”? | 項目「%@」を削除しますか？ | ¿Eliminar «%@»? | Supprimer « %@ » ? | Apagar “%@”?
删除 | 刪除 | Delete | 削除 | Eliminar | Supprimer | Apagar
智能纠错 | 智慧修正 | Corrections | 自動修正 | Correcciones | Corrections | Correções
本地规则处理 | 本機規則處理 | Local rules | ローカルルール | Reglas locales | Règles locales | Regras locais
关闭后仍可使用自定义词库。常见网址、邮箱、路径和反引号中的代码会跳过替换。 | 關閉後仍可使用自訂詞庫。常見網址、電子郵件、路徑和反引號中的程式碼會略過取代。 | Your dictionary works without this. Web and email addresses, paths and code in backquotes are left alone. | オフでも辞書は使えます。URL、メールアドレス、パス、バッククォート内のコードは置き換えません。 | Tu diccionario funciona sin esto. No se tocan direcciones web y de correo, rutas ni código entre comillas invertidas. | Votre dictionnaire fonctionne sans cette option. Adresses web et e-mail, chemins et code entre accents graves restent intacts. | O seu dicionário funciona sem isto. Endereços web e de e-mail, caminhos e código entre crases não mudam.
默认模式 | 預設模式 | Default mode | デフォルト | Por defecto | Mode par défaut | Modo padrão
查找应用 | 尋找 App | Find app | アプリを検索 | Buscar app | Rechercher | Buscar app
添加应用 | 加入 App | Add App | アプリを追加 | Añadir app | Ajouter | Adicionar app
当前已手动指定模式，应用设置暂不生效。 | 目前已手動指定模式，App 設定暫不生效。 | A fixed mode is on, so app settings are not used. | モードを固定中のため、アプリ別の設定は使われません。 | Hay un modo fijo, así que no se usan los ajustes por app. | Un mode fixe est actif, les réglages par app sont ignorés. | Há um modo fixo, então os ajustes por app não são usados.
恢复自动切换 | 恢復自動切換 | Switch Automatically | 自動に戻す | Volver a automático | Revenir en automatique | Voltar ao automático
没有单独设置的应用使用默认模式。浏览器按整个应用匹配。 | 沒有單獨設定的 App 使用預設模式。瀏覽器依整個 App 比對。 | Other apps use the default mode. A browser counts as one app. | 設定していないアプリはデフォルトを使います。ブラウザは 1 つのアプリとして扱います。 | Las demás apps usan el modo por defecto. Un navegador cuenta como una sola app. | Les autres apps utilisent le mode par défaut. Un navigateur compte comme une seule app. | Os outros apps usam o modo padrão. Um navegador conta como um só app.
已单独设置 | 已單獨設定 | Set by You | 個別に設定済み | Configuradas por ti | Définies par vous | Definidos por você
已安装的应用 | 已安裝的 App | Installed Apps | インストール済みのアプリ | Apps instaladas | Apps installées | Apps instalados
没有找到应用 | 找不到 App | No apps found | アプリが見つかりません | No se encontraron apps | Aucune app trouvée | Nenhum app encontrado
没有匹配的应用 | 沒有符合的 App | No matching apps | 一致するアプリがありません | Ninguna app coincide | Aucune app correspondante | Nenhum app corresponde
好 | 好 | OK | OK | Aceptar | OK | OK
固定原文 | 固定原文 | Always raw | 常に原文 | Siempre original | Toujours brut | Sempre original
默认（%@） | 預設（%@） | Default (%@) | デフォルト（%@） | Por defecto (%@) | Par défaut (%@) | Padrão (%@)
添加 | 加入 | Add | 追加 | Añadir | Ajouter | Adicionar
无法读取此应用的标识。 | 無法讀取此 App 的識別碼。 | Cannot read this app’s identifier. | このアプリの識別子を読み取れません。 | No se puede leer el identificador de esta app. | Impossible de lire l’identifiant de cette app. | Não é possível ler o identificador deste app.
该终端已固定使用原文模式。 | 此終端機已固定使用原文模式。 | This terminal always uses Raw mode. | このターミナルは常に原文モードを使います。 | Este terminal siempre usa el modo Original. | Ce terminal utilise toujours le mode Brut. | Este terminal sempre usa o modo Original.
本地智能润色 | 本機智慧潤飾 | Polish text on this Mac | この Mac で文章を校正 | Pulir texto en este Mac | Retoucher le texte sur ce Mac | Refinar texto neste Mac
非思考模式 | 非思考模式 | no reasoning | 推論なし | sin razonamiento | sans raisonnement | sem raciocínio
先应用词库与纠错，再用本机模型整理语句。模型空闲 2 分钟后释放。 | 先套用詞庫與修正，再用本機模型整理語句。模型閒置 2 分鐘後釋放。 | Applies your dictionary and corrections, then tidies sentences with a local model. The model unloads after 2 idle minutes. | 辞書と修正を適用してから、ローカルモデルで文章を整えます。2 分間使わないとモデルを解放します。 | Aplica tu diccionario y las correcciones, y luego ordena las frases con un modelo local. El modelo se descarga de la memoria tras 2 minutos sin uso. | Applique votre dictionnaire et les corrections, puis retouche les phrases avec un modèle local. Le modèle quitte la mémoire après 2 minutes d’inactivité. | Aplica o seu dicionário e as correções e depois ajusta as frases com um modelo local. O modelo sai da memória após 2 minutos sem uso.
清理口头禅和重复，保留聊天语气 | 清理口頭禪和重複，保留聊天語氣 | removes fillers and repeats, keeps a chat tone | つなぎ言葉と重複を除き、会話の口調は残す | quita muletillas y repeticiones, mantiene el tono de chat | retire hésitations et répétitions, garde le ton | remove hesitações e repetições, mantém o tom
整理请求，保留要求和操作顺序 | 整理請求，保留要求和操作順序 | tidies the request, keeps requirements and order | 依頼を整え、要件と手順は残す | ordena la petición, mantiene requisitos y orden | clarifie la demande, garde exigences et ordre | organiza o pedido, mantém requisitos e ordem
理顺语句，补全标点 | 理順語句，補全標點 | smooths sentences, completes punctuation | 文を整え、句読点を補う | suaviza las frases, completa la puntuación | fluidifie les phrases, complète la ponctuation | suaviza as frases, completa a pontuação
编程和原文模式跳过润色。检测到关键内容变化时，自动保留润色前的文字。 | 程式和原文模式略過潤飾。偵測到關鍵內容變化時，自動保留潤飾前的文字。 | Code and Raw are never polished. If key content would change, the unpolished text is kept. | コードと原文モードでは校正しません。重要な内容が変わる場合は、校正前のテキストを使います。 | Los modos Código y Original nunca se pulen. Si cambiara algo importante, se mantiene el texto sin pulir. | Les modes Code et Brut ne sont jamais retouchés. Si un contenu important changeait, le texte non retouché est conservé. | Os modos Código e Original nunca são refinados. Se algo importante mudar, o texto sem refinar é mantido.
设置 | 設定 | Settings | 設定 | Ajustes | Réglages | Ajustes
自定义词库 | 自訂詞庫 | Dictionary | 辞書 | Diccionario | Dictionnaire | Dicionário
效果预览 | 效果預覽 | Preview | プレビュー | Vista previa | Aperçu | Prévia
润色中… | 潤飾中… | Polishing… | 校正中… | Puliendo… | Retouche… | Refinando…
试润色 | 試潤飾 | Try Polishing | 校正を試す | Probar | Essayer | Testar
输入一句话试试 | 輸入一句話試試 | Type a sentence to try | 文を入力して試す | Escribe una frase para probar | Saisissez une phrase pour essayer | Digite uma frase para testar
词库与纠错没有需要修改的地方 | 詞庫與修正沒有需要修改的地方 | Nothing for the dictionary or corrections to change | 辞書と修正で変わるところはありません | El diccionario y las correcciones no cambian nada | Rien à changer pour le dictionnaire et les corrections | O dicionário e as correções não mudam nada
模型 | 模型 | Models | モデル | Modelos | Modèles | Modelos
连不上 %@，已下载的部分会保留。 | 無法連線到 %@，已下載的部分會保留。 | %@ cannot be reached. The downloaded part is kept. | %@ に接続できません。ダウンロード済みの部分は残ります。 | No se puede conectar con %@. La parte descargada se conserva. | Connexion à %@ impossible. La partie téléchargée est conservée. | Não é possível conectar a %@. A parte baixada foi mantida.
下载中断，已下载的部分会保留。 | 下載中斷，已下載的部分會保留。 | The download stopped. The downloaded part is kept. | ダウンロードが中断しました。ダウンロード済みの部分は残ります。 | La descarga se detuvo. La parte descargada se conserva. | Téléchargement interrompu. La partie téléchargée est conservée. | O download parou. A parte baixada foi mantida.
下载服务器返回错误 %@，请稍后再试。 | 下載伺服器傳回錯誤 %@，請稍後再試。 | Server error %@, try again later. | サーバがエラー %@ を返しました。しばらくしてからお試しください。 | Error %@ del servidor. Inténtalo más tarde. | Erreur %@ du serveur. Réessayez plus tard. | Erro %@ do servidor. Tente mais tarde.
校验没有通过，下载的文件已删除，请重新下载。 | 檢查沒有通過，下載的檔案已刪除，請重新下載。 | The file failed its check and was deleted. Download it again. | ファイルの確認に失敗したため削除しました。もう一度ダウンロードしてください。 | El archivo no pasó la comprobación y se eliminó. Descárgalo de nuevo. | Fichier non conforme, supprimé. Téléchargez-le de nouveau. | O arquivo não passou na verificação e foi apagado. Baixe de novo.
磁盘空间不足，请先腾出空间。 | 磁碟空間不足，請先騰出空間。 | Not enough disk space. Free some space first. | ディスクの空き領域が足りません。空きを増やしてください。 | No hay espacio suficiente en el disco. Libera espacio primero. | Espace disque insuffisant. Libérez d’abord de l’espace. | Espaço em disco insuficiente. Libere espaço primeiro.
无法写入应用数据文件夹。 | 無法寫入 App 資料檔案夾。 | Cannot write to the app data folder. | アプリのデータフォルダに書き込めません。 | No se puede escribir en la carpeta de datos de la app. | Impossible d’écrire dans le dossier de données de l’app. | Não é possível gravar na pasta de dados do app.
所选文件不是需要的版本，没有导入。 | 所選檔案不是需要的版本，沒有匯入。 | This is not the required file version. Nothing was imported. | 必要なバージョンのファイルではないため、読み込みませんでした。 | No es la versión necesaria del archivo. No se importó nada. | Ce n’est pas la version requise du fichier. Rien n’a été importé. | Não é a versão necessária do arquivo. Nada foi importado.
未找到 %@，请在“模型”页下载 | 找不到 %@，請在「模型」頁下載 | %@ not found. Download it in Models | %@ が見つかりません。「モデル」でダウンロードしてください | No se encontró %@. Descárgalo en «Modelos» | %@ introuvable. Téléchargez-le dans « Modèles » | %@ não encontrado. Baixe em “Modelos”
需要下载语音模型 | 需要下載語音模型 | speech model needed | 音声モデルが必要です | falta un modelo de voz | modèle vocal requis | falta um modelo de voz
管理模型… | 管理模型… | Manage Models… | モデルを管理… | Gestionar modelos… | Gérer les modèles… | Gerenciar modelos…
还没有润色模型。它是可选的，不影响听写。 | 還沒有潤飾模型。它是可選的，不影響聽寫。 | No polishing model yet. It is optional, dictation works without it. | 校正モデルがありません。なくても音声入力は使えます。 | Aún no hay modelo para pulir. Es opcional, el dictado funciona sin él. | Pas encore de modèle de retouche. Facultatif, la dictée fonctionne sans. | Ainda não há modelo para refinar. É opcional, o ditado funciona sem ele.
前往下载 | 前往下載 | Go to Download | ダウンロードへ | Ir a la descarga | Aller au téléchargement | Ir para o download
⚠︎ 需要下载语音模型… | ⚠︎ 需要下載語音模型… | ⚠︎ Download a Speech Model… | ⚠︎ 音声モデルをダウンロード… | ⚠︎ Descargar un modelo de voz… | ⚠︎ Télécharger un modèle vocal… | ⚠︎ Baixar um modelo de voz…
请先下载语音模型 | 請先下載語音模型 | Download a speech model first | 先に音声モデルをダウンロードしてください | Primero descarga un modelo de voz | Téléchargez d’abord un modèle vocal | Primeiro baixe um modelo de voz
语音模型下载中，%@ | 語音模型下載中，%@ | Downloading speech model, %@ | 音声モデルをダウンロード中、%@ | Descargando el modelo de voz, %@ | Téléchargement du modèle vocal, %@ | Baixando o modelo de voz, %@
正在校验语音模型… | 正在檢查語音模型… | Checking the speech model… | 音声モデルを確認中… | Comprobando el modelo de voz… | Vérification du modèle vocal… | Verificando o modelo de voz…
适合中文和英语，速度快。 | 適合中文和英語，速度快。 | Best for Chinese and English. Fast. | 中国語と英語向き。高速です。 | Ideal para chino e inglés. Rápido. | Idéal pour le chinois et l’anglais. Rapide. | Ideal para chinês e inglês. Rápido.
适合日语、西班牙语、法语、葡萄牙语等语言。 | 適合日語、西班牙語、法語、葡萄牙語等語言。 | Best for Japanese, Spanish, French, Portuguese and others. | 日本語、スペイン語、フランス語、ポルトガル語などに向いています。 | Ideal para japonés, español, francés, portugués y otros. | Idéal pour le japonais, l’espagnol, le français, le portugais, etc. | Ideal para japonês, espanhol, francês, português e outros.
整理中文语句和标点。不下载也能听写。 | 整理中文語句和標點。不下載也能聽寫。 | Tidies Chinese sentences and punctuation. Not needed for dictation. | 中国語の文と句読点を整えます。なくても音声入力は使えます。 | Ordena frases y puntuación en chino. No hace falta para dictar. | Retouche les phrases et la ponctuation du chinois. Inutile pour dicter. | Ajusta frases e pontuação em chinês. Não é necessário para ditar.
选择已下载的 %@ | 選擇已下載的 %@ | Choose the downloaded %@ | ダウンロード済みの %@ を選択 | Elige el archivo %@ descargado | Choisissez le fichier %@ téléchargé | Escolha o arquivo %@ baixado
准备好了 | 準備好了 | You’re ready | 準備ができました | Todo listo | Tout est prêt | Tudo pronto
欢迎使用 Sayfall | 歡迎使用 Sayfall | Welcome to Sayfall | Sayfall へようこそ | Te damos la bienvenida a Sayfall | Bienvenue dans Sayfall | Boas-vindas ao Sayfall
说话就能输入文字。完成下面几步就可以开始。 | 說話就能輸入文字。完成下面幾步就可以開始。 | Type by talking. Finish these steps to begin. | 話すだけで文字を入力できます。次の手順で準備しましょう。 | Escribe hablando. Completa estos pasos para empezar. | Écrivez en parlant. Suivez ces étapes pour commencer. | Escreva falando. Conclua estas etapas para começar.
下载语音模型 | 下載語音模型 | Download a speech model | 音声モデルをダウンロード | Descarga un modelo de voz | Téléchargez un modèle vocal | Baixe um modelo de voz
你主要说什么语言？ | 你主要說什麼語言？ | What language do you mostly speak? | 主に話す言語 | ¿Qué idioma hablas más? | Quelle langue parlez-vous le plus ? | Que idioma você mais fala?
其他语言 | 其他語言 | Other languages | その他の言語 | Otros idiomas | Autres langues | Outros idiomas
允许使用麦克风 | 允許使用麥克風 | Allow the microphone | マイクの使用を許可 | Permite el micrófono | Autorisez le micro | Permita o microfone
只在听写或测试时收音，录音不写入磁盘。 | 只在聽寫或測試時收音，錄音不會寫入磁碟。 | On only while you dictate or test. Recordings are never written to disk. | 音声入力とテストの間だけ使います。録音はディスクに保存しません。 | Solo se usa al dictar o probar. Las grabaciones no se guardan en el disco. | Utilisé seulement pour dicter ou tester. L’audio n’est jamais écrit sur le disque. | Só é usado ao ditar ou testar. As gravações nunca são salvas no disco.
允许自动粘贴（可选） | 允許自動貼上（可選） | Allow automatic paste (optional) | 自動ペーストを許可（任意） | Permite pegar automáticamente (opcional) | Autorisez le collage automatique (facultatif) | Permita colar automaticamente (opcional)
需要“辅助功能”权限。不开启时，说完后自己按 ⌘V。 | 需要「輔助使用」權限。不開啟時，說完後自己按 ⌘V。 | Needs Accessibility access. Without it, press ⌘V yourself. | アクセシビリティの権限が必要です。オフの場合は ⌘V を押してください。 | Requiere el permiso de Accesibilidad. Sin él, pulsa ⌘V. | Nécessite l’autorisation Accessibilité. Sinon, appuyez sur ⌘V. | Requer a permissão de Acessibilidade. Sem ela, pressione ⌘V.
只在你点“下载”后联网。听写始终在这台 Mac 上进行。 | 只在你按「下載」後連線。聽寫始終在這台 Mac 上進行。 | Goes online only when you click Download. Dictation always runs on this Mac. | 「ダウンロード」を押したときだけ通信します。音声入力は常にこの Mac で行います。 | Solo se conecta al pulsar «Descargar». El dictado siempre se hace en este Mac. | Connexion uniquement si vous cliquez sur « Télécharger ». La dictée reste toujours sur ce Mac. | Só se conecta quando você clica em “Baixar”. O ditado é sempre feito neste Mac.
稍后 | 稍後 | Later | あとで | Más tarde | Plus tard | Mais tarde
开始使用 | 開始使用 | Get Started | 使い始める | Empezar | Commencer | Começar
%@，文件已就绪。 | %@，檔案已就緒。 | %@ is in place. | %@ の準備ができました。 | %@ está instalado. | %@ est en place. | %@ está instalado.
已就绪 | 已就緒 | Ready | 準備完了 | Listo | Prêt | Pronto
正在校验… | 正在檢查… | Checking… | 確認中… | Comprobando… | Vérification… | Verificando…
可以先完成后面两步 | 可以先完成後面兩步 | you can do the next steps meanwhile | 先に次の手順へ進めます | puedes seguir con los otros pasos | passez aux étapes suivantes en attendant | você pode seguir com as outras etapas
继续下载 | 繼續下載 | Resume | 再開 | Reanudar | Reprendre | Retomar
下载 | 下載 | Download | ダウンロード | Descargar | Télécharger | Baixar
重新下载 | 重新下載 | Download Again | 再ダウンロード | Descargar de nuevo | Télécharger de nouveau | Baixar de novo
来自 %@ | 來自 %@ | From %@ | 提供元：%@ | De %@ | Depuis %@ | De %@
打开下载网页 | 打開下載網頁 | Open Download Page | ダウンロードページを開く | Abrir la página de descarga | Ouvrir la page de téléchargement | Abrir a página de download
选择已有文件… | 選擇已有檔案… | Choose Existing File… | 既存のファイルを選択… | Elegir un archivo existente… | Choisir un fichier existant… | Escolher um arquivo existente…
语音识别（至少需要一个） | 語音辨識（至少需要一個） | Speech Recognition (at least one) | 音声認識（1 つ以上必要） | Reconocimiento de voz (al menos uno) | Reconnaissance vocale (au moins un) | Reconhecimento de voz (pelo menos um)
智能润色（可选） | 智慧潤飾（可選） | Polish Text (optional) | 文章の校正（任意） | Pulir texto (opcional) | Retouche du texte (facultatif) | Refinar texto (opcional)
下载与保存 | 下載與儲存 | Downloads | ダウンロードと保存 | Descargas | Téléchargements | Downloads
保存位置 | 儲存位置 | Location | 保存場所 | Ubicación | Emplacement | Local
应用数据文件夹 | App 資料檔案夾 | App data folder | アプリのデータフォルダ | Carpeta de datos de la app | Dossier de données de l’app | Pasta de dados do app
只在你点“下载”后联网，从 %@ 下载并自动校验。 | 只在你按「下載」後連線，從 %@ 下載並自動檢查。 | Goes online only when you click Download. Files come from %@ and are checked. | 「ダウンロード」を押したときだけ通信します。%@ から取得し、内容を確認します。 | Solo se conecta al pulsar «Descargar». Los archivos vienen de %@ y se comprueban. | Connexion uniquement si vous cliquez sur « Télécharger ». Les fichiers viennent de %@ et sont vérifiés. | Só se conecta quando você clica em “Baixar”. Os arquivos vêm de %@ e são verificados.
共享模型库 | 共用模型庫 | Shared model library | 共有モデルライブラリ | Biblioteca de modelos compartida | Bibliothèque de modèles partagée | Biblioteca de modelos compartilhada
这些文件与其他应用共用，Sayfall 不会移动或删除它们。 | 這些檔案與其他 App 共用，Sayfall 不會移動或刪除它們。 | Other apps use these files too. Sayfall never moves or deletes them. | ほかのアプリも使うファイルです。Sayfall が移動や削除をすることはありません。 | Otras apps también usan estos archivos. Sayfall nunca los mueve ni los elimina. | D’autres apps utilisent aussi ces fichiers. Sayfall ne les déplace et ne les supprime jamais. | Outros apps também usam estes arquivos. O Sayfall nunca os move nem apaga.
删除 %@？ | 刪除 %@？ | Delete %@? | %@ を削除しますか？ | ¿Eliminar %@? | Supprimer %@ ? | Apagar %@?
只删除应用自己下载的文件。需要时可以重新下载。 | 只刪除 App 自己下載的檔案。需要時可以重新下載。 | Only the file this app downloaded is deleted. You can download it again. | このアプリがダウンロードしたファイルだけを削除します。あとで再ダウンロードできます。 | Solo se elimina el archivo que descargó esta app. Puedes descargarlo de nuevo. | Seul le fichier téléchargé par cette app est supprimé. Vous pourrez le télécharger de nouveau. | Só o arquivo baixado por este app é apagado. Você pode baixá-lo de novo.
推荐 | 推薦 | Recommended | おすすめ | Recomendado | Recommandé | Recomendado
使用中 | 使用中 | In use | 使用中 | En uso | Utilisé | Em uso
已下载 | 已下載 | Downloaded | ダウンロード済み | Descargado | Téléchargé | Baixado
删除下载的文件… | 刪除下載的檔案… | Delete Downloaded File… | ダウンロードしたファイルを削除… | Eliminar el archivo descargado… | Supprimer le fichier téléchargé… | Apagar o arquivo baixado…
更多操作 | 更多操作 | More actions | その他の操作 | Más acciones | Autres actions | Mais ações
使用 | 使用 | Use | 使う | Usar | Utiliser | Usar
添加自己的模型… | 加入自己的模型… | Add Your Own Model… | 自分のモデルを追加… | Añadir tu propio modelo… | Ajouter votre propre modèle… | Adicionar seu próprio modelo…
可以用 Whisper 的 .bin 文件，或受支持的 .gguf 文件。 | 可以用 Whisper 的 .bin 檔案，或受支援的 .gguf 檔案。 | Whisper .bin files or supported .gguf files. | Whisper の .bin ファイルか、対応する .gguf ファイルを使えます。 | Archivos .bin de Whisper o archivos .gguf compatibles. | Fichiers .bin de Whisper ou fichiers .gguf pris en charge. | Arquivos .bin do Whisper ou arquivos .gguf compatíveis.
查看支持的模型 | 檢視支援的模型 | See Supported Models | 対応モデルを見る | Ver modelos compatibles | Voir les modèles pris en charge | Ver modelos compatíveis
自行添加 | 自行加入 | Added by you | 自分で追加 | Añadido por ti | Ajouté par vous | Adicionado por você
你添加的文件，识别效果未经 Sayfall 测试。 | 你加入的檔案，辨識效果未經 Sayfall 測試。 | Your file. Sayfall has not tested its quality. | 追加したファイルです。認識の質は Sayfall では未確認です。 | Tu archivo. Sayfall no ha probado su calidad. | Votre fichier. Sayfall n’a pas testé sa qualité. | Seu arquivo. O Sayfall não testou a qualidade.
选择语音模型文件 | 選擇語音模型檔案 | Choose a speech model file | 音声モデルのファイルを選択 | Elige un archivo de modelo de voz | Choisissez un fichier de modèle vocal | Escolha um arquivo de modelo de voz
正在试用这个模型 | 正在試用這個模型 | Trying this model | モデルを試しています | Probando este modelo | Essai de ce modèle | Testando este modelo
用一句系统语音试着识别，全程在这台 Mac 上进行。 | 用一句系統語音試著辨識，全程在這台 Mac 上進行。 | It listens to one sentence spoken by the system voice. Everything stays on this Mac. | システム音声の一文を認識させます。すべてこの Mac で行います。 | Escucha una frase de la voz del sistema. Todo ocurre en este Mac. | Il écoute une phrase dite par la voix du système. Tout reste sur ce Mac. | Ele ouve uma frase da voz do sistema. Tudo acontece neste Mac.
正在载入模型，大文件可能需要半分钟。 | 正在載入模型，大檔案可能需要半分鐘。 | Loading the model. A large file can take half a minute. | モデルを読み込み中です。大きいファイルは 30 秒ほどかかります。 | Cargando el modelo. Un archivo grande puede tardar medio minuto. | Chargement du modèle. Un gros fichier peut prendre une demi-minute. | Carregando o modelo. Um arquivo grande pode levar meio minuto.
正在复制… | 正在複製… | Copying… | コピー中… | Copiando… | Copie en cours… | Copiando…
原文件不动。 | 原檔案不動。 | The original stays where it is. | 元のファイルはそのまま残ります。 | El original se queda donde está. | L’original reste à sa place. | O original fica onde está.
在另一个磁盘上的大文件需要更久。 | 在另一個磁碟上的大檔案需要更久。 | A large file on another disk takes longer. | 別のディスクにある大きいファイルは時間がかかります。 | Un archivo grande en otro disco tarda más. | Un gros fichier sur un autre disque prend plus de temps. | Um arquivo grande em outro disco demora mais.
可以使用 | 可以使用 | Ready to use | 使えます | Se puede usar | Prêt à l’emploi | Pronto para usar
它听懂了测试语音。 | 它聽懂了測試語音。 | It understood the test sentence. | テスト音声を正しく聞き取りました。 | Ha entendido la frase de prueba. | Il a compris la phrase d’essai. | Ele entendeu a frase de teste.
识别结果和原话差别较大 | 辨識結果和原話差別較大 | The result differs from what was said | 認識結果が元の文とかなり違います | El resultado difiere de lo que se dijo | Le résultat diffère de la phrase dite | O resultado é diferente do que foi dito
它可能不适合你说的语言。你仍然可以添加。 | 它可能不適合你說的語言。你仍然可以加入。 | It may not suit your language. You can still add it. | 話す言語に合わない可能性があります。追加はできます。 | Puede que no sirva para tu idioma. Aun así puedes añadirlo. | Il ne convient peut-être pas à votre langue. Vous pouvez quand même l’ajouter. | Talvez não sirva para o seu idioma. Você ainda pode adicioná-lo.
文件 | 檔案 | File | ファイル | Archivo | Fichier | Arquivo
原话 | 原話 | Spoken | 元の文 | Frase | Phrase | Frase
识别结果 | 辨識結果 | Result | 認識結果 | Resultado | Résultat | Resultado
用时 | 用時 | Time | 時間 | Tiempo | Durée | Tempo
%.1f 秒 | %.1f 秒 | %.1f s | %.1f 秒 | %.1f s | %.1f s | %.1f s
文件会复制到应用数据文件夹，原文件不动。Sayfall 无法确认文件来源，请只添加你信任的模型。 | 檔案會複製到 App 資料檔案夾，原檔案不動。Sayfall 無法確認檔案來源，請只加入你信任的模型。 | The file is copied to the app data folder and the original stays. Sayfall cannot verify where it came from, so add only models you trust. | ファイルはアプリのデータフォルダにコピーされ、元のファイルは残ります。Sayfall は入手元を確認できません。信頼できるモデルだけを追加してください。 | El archivo se copia a la carpeta de datos de la app y el original se conserva. Sayfall no puede comprobar su origen: añade solo modelos de confianza. | Le fichier est copié dans le dossier de données de l’app et l’original est conservé. Sayfall ne peut pas vérifier sa provenance : n’ajoutez que des modèles de confiance. | O arquivo é copiado para a pasta de dados do app e o original é mantido. O Sayfall não pode verificar a origem: adicione só modelos em que você confia.
只添加 | 只加入 | Only Add | 追加のみ | Solo añadir | Ajouter seulement | Só adicionar
添加并使用 | 加入並使用 | Add and Use | 追加して使う | Añadir y usar | Ajouter et utiliser | Adicionar e usar
没有添加这个文件 | 沒有加入這個檔案 | This file was not added | このファイルは追加されませんでした | No se ha añadido este archivo | Ce fichier n’a pas été ajouté | Este arquivo não foi adicionado
这是原始格式的模型，需要先转换。 | 這是原始格式的模型，需要先轉換。 | This model is in its original format and must be converted first. | 元の形式のモデルです。先に変換が必要です。 | Este modelo está en su formato original y antes hay que convertirlo. | Ce modèle est au format d’origine et doit d’abord être converti. | Este modelo está no formato original e precisa ser convertido antes.
这不是 Sayfall 能读取的模型文件。 | 這不是 Sayfall 能讀取的模型檔案。 | Sayfall cannot read this kind of file. | Sayfall で読めるモデルファイルではありません。 | Sayfall no puede leer este tipo de archivo. | Sayfall ne peut pas lire ce type de fichier. | O Sayfall não consegue ler este tipo de arquivo.
已经添加过同名的模型。 | 已經加入過同名的模型。 | A model with this name is already added. | 同じ名前のモデルが追加済みです。 | Ya hay un modelo añadido con este nombre. | Un modèle portant ce nom est déjà ajouté. | Já existe um modelo adicionado com este nome.
无法在这台 Mac 上生成测试语音。 | 無法在這台 Mac 上產生測試語音。 | This Mac could not speak the test sentence. | この Mac でテスト音声を作成できません。 | Este Mac no pudo generar la frase de prueba. | Ce Mac n’a pas pu prononcer la phrase d’essai. | Este Mac não conseguiu gerar a frase de teste.
识别引擎不支持这个模型，或者文件已损坏。 | 辨識引擎不支援這個模型，或者檔案已損壞。 | The speech engine does not support this model, or the file is damaged. | 音声エンジンがこのモデルに対応していないか、ファイルが壊れています。 | El motor de voz no admite este modelo o el archivo está dañado. | Le moteur vocal ne prend pas en charge ce modèle ou le fichier est endommagé. | O mecanismo de voz não aceita este modelo ou o arquivo está danificado.
模型可以载入，但没有识别出文字。 | 模型可以載入，但沒有辨識出文字。 | The model loads but recognized no words. | モデルは読み込めましたが、文字を認識できませんでした。 | El modelo se carga, pero no ha reconocido palabras. | Le modèle se charge, mais n’a reconnu aucun mot. | O modelo carrega, mas não reconheceu palavras.
请找同一个模型的转换版，文件名通常以 .gguf 结尾。Whisper 用 ggml 开头的 .bin 文件。 | 請找同一個模型的轉換版，檔名通常以 .gguf 結尾。Whisper 用 ggml 開頭的 .bin 檔案。 | Look for a converted version of the same model, usually a .gguf file. For Whisper, use a .bin file whose name starts with ggml. | 同じモデルの変換版を探してください。通常は .gguf ファイルです。Whisper は ggml で始まる .bin ファイルを使います。 | Busca una versión convertida del mismo modelo, normalmente un archivo .gguf. Para Whisper, un archivo .bin cuyo nombre empiece por ggml. | Cherchez une version convertie du même modèle, en général un fichier .gguf. Pour Whisper, un fichier .bin dont le nom commence par ggml. | Procure uma versão convertida do mesmo modelo, em geral um arquivo .gguf. Para o Whisper, um arquivo .bin cujo nome comece com ggml.
选择其他文件… | 選擇其他檔案… | Choose Another File… | 別のファイルを選択… | Elegir otro archivo… | Choisir un autre fichier… | Escolher outro arquivo…
移除 %@？ | 移除 %@？ | Remove %@? | %@ を取り除きますか？ | ¿Quitar %@? | Retirer %@ ? | Remover %@?
移除 | 移除 | Remove | 取り除く | Quitar | Retirer | Remover
移除这个模型… | 移除這個模型… | Remove This Model… | このモデルを取り除く… | Quitar este modelo… | Retirer ce modèle… | Remover este modelo…
只删除应用里的副本，你原来的文件不受影响。 | 只刪除 App 裡的副本，你原來的檔案不受影響。 | Only the copy inside the app is deleted. Your original file is not affected. | アプリ内のコピーだけを削除します。元のファイルには影響しません。 | Solo se borra la copia de la app. Tu archivo original no cambia. | Seule la copie de l’app est supprimée. Votre fichier d’origine n’est pas touché. | Só a cópia no app é apagada. Seu arquivo original não é afetado.
移除后改用 %@。 | 移除後改用 %@。 | %@ will be used instead. | 以後は %@ を使います。 | Después se usará %@. | %@ sera utilisé à la place. | Depois disso, %@ será usado.
识别失败，请换一个模型 | 辨識失敗，請換一個模型 | Recognition failed. Try another model | 認識に失敗しました。別のモデルを試してください | Error de reconocimiento. Prueba otro modelo | Échec de la reconnaissance. Essayez un autre modèle | Falha no reconhecimento. Tente outro modelo
%.2f GB | %.2f GB | %.2f GB | %.2f GB | %.2f GB | %.2f Go | %.2f GB
%@ MB | %@ MB | %@ MB | %@ MB | %@ MB | %@ Mo | %@ MB
"""
}

/// Interface text in the current language. Untranslated text stays Chinese; Tests/main.swift reports it.
func L(_ key: String, _ arguments: CVarArg...) -> String {
    let language = L10n.current
    let index = AppLanguage.available.firstIndex(of: language) ?? 0
    let text = L10n.table[key]?[index] ?? key
    return arguments.isEmpty ? text : String(format: text, locale: Locale(identifier: language.rawValue), arguments: arguments)
}

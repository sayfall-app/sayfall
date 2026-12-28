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
默认在这台 Mac 上识别。只在下载模型，或你使用第三方模型时联网。 | 預設在這台 Mac 上辨識。只在下載模型，或你使用第三方模型時連線。 | Speech is recognized on this Mac by default. It goes online only to download models or when you use an online model. | 音声の認識は標準でこの Mac で行います。通信するのは、モデルのダウンロード時と外部モデルを使うときだけです。 | La voz se reconoce en este Mac de forma predeterminada. Solo se conecta para descargar modelos o cuando usas un modelo en línea. | Par défaut, la voix est reconnue sur ce Mac. Connexion uniquement pour télécharger des modèles ou si vous utilisez un modèle en ligne. | Por padrão, a fala é reconhecida neste Mac. Só se conecta para baixar modelos ou quando você usa um modelo online.
听写的录音发给 %@ 识别，润色在这台 Mac 上运行。录音不写入磁盘。 | 聽寫的錄音會傳給 %@ 辨識，潤飾在這台 Mac 上執行。錄音不會寫入磁碟。 | Dictation is sent to %@ for recognition and polished on this Mac. Recordings are never written to disk. | 音声入力の録音は %@ に送って認識し、校正はこの Mac で行います。録音はディスクに保存しません。 | El dictado se envía a %@ para reconocerlo y se pule en este Mac. Las grabaciones no se guardan en el disco. | La dictée est envoyée à %@ pour être reconnue, puis retouchée sur ce Mac. L’audio n’est jamais écrit sur le disque. | O ditado é enviado à %@ para reconhecimento e refinado neste Mac. As gravações nunca são salvas no disco.
用 %@ 识别听写？ | 用 %@ 辨識聽寫？ | Use %@ for dictation? | 音声入力を %@ で認識しますか？ | ¿Reconocer el dictado con %@? | Reconnaître la dictée avec %@ ? | Reconhecer o ditado com a %@?
用 %@ 识别笔记？ | 用 %@ 辨識筆記？ | Use %@ for notes? | メモを %@ で認識しますか？ | ¿Reconocer las notas con %@? | Reconnaître les notes avec %@ ? | Reconhecer as notas com a %@?
以后每次听写的录音都会发给 %@，按时长收费。 | 以後每次聽寫的錄音都會傳給 %@，按時長收費。 | From now on, every dictation is sent to %@ and billed by length. | 今後、音声入力の録音は毎回 %@ に送信され、長さに応じて料金がかかります。 | A partir de ahora, cada dictado se enviará a %@ y se cobra por duración. | Désormais, chaque dictée est envoyée à %@ et facturée à la durée. | A partir de agora, cada ditado é enviado à %@ e cobrado por duração.
以后每条笔记的录音都会发给 %@，按时长收费。 | 以後每條筆記的錄音都會傳給 %@，按時長收費。 | From now on, the recording of every note is sent to %@ and billed by length. | 今後、メモの録音は毎回 %@ に送信され、長さに応じて料金がかかります。 | A partir de ahora, la grabación de cada nota se enviará a %@ y se cobra por duración. | Désormais, l’enregistrement de chaque note est envoyé à %@ et facturé à la durée. | A partir de agora, a gravação de cada nota é enviada à %@ e cobrada por duração.
连不上时改用本机识别。 | 連不上時改用本機辨識。 | If it can’t be reached, this Mac takes over. | 接続できないときは、この Mac で認識します。 | Si no se puede conectar, se reconoce en este Mac. | Si la connexion échoue, ce Mac prend le relais. | Se não for possível conectar, este Mac assume.
%@在用 | %@使用中 | In use: %@ | %@で使用中 | En uso: %@ | Utilisé : %@ | Em uso: %@
%@会改用本机模型。 | %@會改用本機模型。 | Goes back to a model on this Mac: %@. | %@はこの Mac のモデルに戻ります。 | Volverá a usar un modelo de este Mac: %@. | Repasse à un modèle de ce Mac : %@. | Volta a usar um modelo deste Mac: %@.
正在用 %@ 识别… | 正在用 %@ 辨識… | Recognizing with %@… | %@ で認識中… | Reconociendo con %@… | Reconnaissance avec %@… | Reconhecendo com a %@…
时间到，正在用 %@ 识别… | 時間到，正在用 %@ 辨識… | Time is up. Recognizing with %@… | 時間になりました。%@ で認識中… | Tiempo agotado. Reconociendo con %@… | Temps écoulé. Reconnaissance avec %@… | Tempo esgotado. Reconhecendo com a %@…
%@ 余额不足 | %@ 餘額不足 | No %@ credit left | %@ の残高不足 | Sin saldo en %@ | Crédit %@ épuisé | Sem saldo na %@
%@ 密钥无效 | %@ 金鑰無效 | %@ key not valid | %@ のキーが無効 | Clave de %@ no válida | Clé %@ non valide | Chave da %@ inválida
连不上 %@ | 連不上 %@ | Can’t reach %@ | %@ に接続できません | Sin conexión con %@ | %@ injoignable | Sem conexão com a %@
%@ 没有回应 | %@ 沒有回應 | No answer from %@ | %@ の応答なし | %@ no responde | Pas de réponse de %@ | %@ não responde
%@ 不能使用 | %@ 無法使用 | %@ can’t be used | %@ は使えません | No se puede usar %@ | %@ inutilisable | Não é possível usar a %@
%@，改用本机识别… | %@，改用本機辨識… | %@. Using this Mac… | %@。この Mac で認識中… | %@. Usando este Mac… | %@. Reconnaissance sur ce Mac… | %@. Usando este Mac…
%@，可在菜单里重试 | %@，可在選單裡重試 | %@. Try again from the menu | %@。メニューから再試行できます | %@. Reintenta desde el menú | %@. Réessayez depuis le menu | %@. Tente de novo pelo menu
没有识别出来，可在菜单里重试 | 沒有辨識出來，可在選單裡重試 | Not recognized. Try again from the menu | 認識できませんでした。メニューから再試行できます | No se reconoció. Reintenta desde el menú | Non reconnu. Réessayez depuis le menu | Não reconhecido. Tente de novo pelo menu
重试刚才的录音 | 重試剛才的錄音 | Try Last Recording Again | 直前の録音を再試行 | Reintentar la última grabación | Réessayer le dernier enregistrement | Tentar a última gravação de novo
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
听写的识别和润色均在这台 Mac 上运行。录音不写入磁盘。 | 聽寫的辨識和潤飾均在這台 Mac 上執行。錄音不會寫入磁碟。 | Dictation is recognized and polished on this Mac. Recordings are never written to disk. | 音声入力の認識と校正はこの Mac 上で行います。録音はディスクに保存しません。 | El dictado se reconoce y se pule en este Mac. Las grabaciones no se guardan en el disco. | La dictée est reconnue et retouchée sur ce Mac. L’audio n’est jamais écrit sur le disque. | O ditado é reconhecido e refinado neste Mac. As gravações nunca são salvas no disco.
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
识别模型 | 辨識模型 | Model | 認識モデル | Modelo | Modèle | Modelo
识别语言 | 辨識語言 | Spoken language | 話す言語 | Idioma hablado | Langue parlée | Idioma falado
自动检测 | 自動偵測 | Detect automatically | 自動検出 | Detección automática | Détection automatique | Detecção automática
简体中文 | 簡體中文 | Simplified Chinese | 中国語（簡体字） | Chino simplificado | Chinois simplifié | Chinês simplificado
中文统一输出为简体，其他语言保持原样。使用 Whisper 时可以指定语言。 | 中文統一輸出為簡體，其他語言保持原樣。使用 Whisper 時可以指定語言。 | Chinese is written in Simplified characters. Other languages stay as they are. With Whisper you can choose the language. | 中国語は簡体字で出力し、ほかの言語はそのまま出力します。Whisper では言語を選べます。 | El chino se escribe en caracteres simplificados. Los demás idiomas no cambian. Con Whisper puedes elegir el idioma. | Le chinois est écrit en caractères simplifiés. Les autres langues restent inchangées. Avec Whisper, vous pouvez choisir la langue. | O chinês é escrito em caracteres simplificados. Os outros idiomas não mudam. Com o Whisper, você pode escolher o idioma.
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
保存位置 | 儲存位置 | Location | 保存場所 | Ubicación | Emplacement | Local
点“下载”后从 %@ 下载并自动校验。 | 按「下載」後從 %@ 下載並自動檢查。 | Files come from %@ after you click Download and are checked. | 「ダウンロード」を押すと %@ から取得し、内容を確認します。 | Al pulsar «Descargar», los archivos vienen de %@ y se comprueban. | Après un clic sur « Télécharger », les fichiers viennent de %@ et sont vérifiés. | Ao clicar em “Baixar”, os arquivos vêm de %@ e são verificados.
这些文件与其他应用共用，Sayfall 不会移动或删除它们。 | 這些檔案與其他 App 共用，Sayfall 不會移動或刪除它們。 | Other apps use these files too. Sayfall never moves or deletes them. | ほかのアプリも使うファイルです。Sayfall が移動や削除をすることはありません。 | Otras apps también usan estos archivos. Sayfall nunca los mueve ni los elimina. | D’autres apps utilisent aussi ces fichiers. Sayfall ne les déplace et ne les supprime jamais. | Outros apps também usam estes arquivos. O Sayfall nunca os move nem apaga.
删除 %@？ | 刪除 %@？ | Delete %@? | %@ を削除しますか？ | ¿Eliminar %@? | Supprimer %@ ? | Apagar %@?
只删除应用自己下载的文件。需要时可以重新下载。 | 只刪除 App 自己下載的檔案。需要時可以重新下載。 | Only the file this app downloaded is deleted. You can download it again. | このアプリがダウンロードしたファイルだけを削除します。あとで再ダウンロードできます。 | Solo se elimina el archivo que descargó esta app. Puedes descargarlo de nuevo. | Seul le fichier téléchargé par cette app est supprimé. Vous pourrez le télécharger de nouveau. | Só o arquivo baixado por este app é apagado. Você pode baixá-lo de novo.
推荐 | 推薦 | Recommended | おすすめ | Recomendado | Recommandé | Recomendado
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
改正上次结果… | 改正上次結果… | Correct Last Result… | 前回の結果を直す… | Corregir último resultado… | Corriger le dernier résultat… | Corrigir último resultado…
改正上次结果 | 改正上次結果 | Correct Last Result | 前回の結果を直す | Corregir último resultado | Corriger le dernier résultat | Corrigir último resultado
把听错的字直接改对，改动只用于词库和复制。 | 把聽錯的字直接改對，改動只用於詞庫和拷貝。 | Fix what was misheard. Changes are used only for the dictionary and for copying. | 聞き間違いを直してください。変更は辞書とコピーにだけ使います。 | Corrige lo que se oyó mal. Los cambios solo sirven para el diccionario y para copiar. | Corrigez ce qui a été mal entendu. Les changements ne servent qu’au dictionnaire et à la copie. | Corrija o que foi ouvido errado. As mudanças só valem para o dicionário e para copiar.
加入词库 | 加入詞庫 | Add to Dictionary | 辞書に追加 | Añadir al diccionario | Ajouter au dictionnaire | Adicionar ao dicionário
修改 | 修改 | Edit | 編集 | Editar | Modifier | Editar
修改词条 | 修改詞條 | Edit Entry | 項目を編集 | Editar entrada | Modifier l’entrée | Editar entrada
已加入词库 | 已加入詞庫 | Added to dictionary | 辞書に追加しました | Añadido al diccionario | Ajouté au dictionnaire | Adicionado ao dicionário
没有加入，词库已有变化 | 沒有加入，詞庫已有變化 | Not added, the dictionary has changed | 辞書が変わったため追加していません | No se añadió, el diccionario ha cambiado | Non ajouté, le dictionnaire a changé | Não adicionado, o dicionário mudou
关闭 | 關閉 | Close | 閉じる | Cerrar | Fermer | Fechar
已撤销 | 已還原 | Undone | 取り消しました | Deshecho | Annulé | Desfeito
复制改好的文字 | 拷貝改好的文字 | Copy Corrected Text | 直した文章をコピー | Copiar texto corregido | Copier le texte corrigé | Copiar texto corrigido
词库已关闭。启用词库后才能加入词条。 | 詞庫已關閉。啟用詞庫後才能加入詞條。 | The dictionary is off. Turn it on to add entries. | 辞書がオフです。追加するにはオンにしてください。 | El diccionario está desactivado. Actívalo para añadir entradas. | Le dictionnaire est désactivé. Activez-le pour ajouter des entrées. | O dicionário está desativado. Ative-o para adicionar entradas.
改好后，这里会列出可以加入的词。 | 改好後，這裡會列出可以加入的詞。 | After you make corrections, terms you can add appear here. | 直すと、追加できる語句がここに並びます。 | Cuando corrijas algo, aquí verás los términos que puedes añadir. | Après vos corrections, les termes à ajouter s’affichent ici. | Depois das correções, os termos que você pode adicionar aparecem aqui.
没有可以直接加入的词。需要时可在设置的词库中添加。 | 沒有可以直接加入的詞。需要時可在設定的詞庫中新增。 | Nothing here can be added directly. You can add entries in the dictionary settings. | そのまま追加できる語句はありません。必要なら設定の辞書で追加できます。 | No hay nada que añadir directamente. Puedes crear entradas en los ajustes del diccionario. | Rien à ajouter directement. Vous pouvez créer des entrées dans les réglages du dictionnaire. | Nada pode ser adicionado diretamente. Você pode criar entradas nos ajustes do dicionário.
改正听错的词后，询问是否加入词库 | 改正聽錯的詞後，詢問是否加入詞庫 | After I fix a misheard word, offer to add it | 聞き間違いを直したら、辞書に追加するか確認する | Al corregir una palabra mal oída, ofrecer añadirla | Quand je corrige un mot mal entendu, proposer de l’ajouter | Ao corrigir uma palavra ouvida errado, oferecer para adicionar
粘贴后一分钟内，只读取听写的那一段和前后少量文字，在本机比对，不保存。密码框和终端不读取。 | 貼上後一分鐘內，只讀取聽寫的那一段和前後少量文字，在本機比對，不儲存。密碼欄和終端機不讀取。 | For one minute after pasting, reads only the dictated passage and a few characters around it. Compared on this Mac, never saved. Password fields and terminals are not read. | 貼り付け後 1 分間、音声入力した部分と前後の数文字だけを読み取り、この Mac 上で比べます。保存はしません。パスワード欄とターミナルは読み取りません。 | Durante un minuto tras pegar, lee solo el texto dictado y unos pocos caracteres alrededor. Se compara en este Mac y no se guarda. No lee contraseñas ni terminales. | Pendant une minute après le collage, seuls le passage dicté et quelques caractères autour sont lus. La comparaison se fait sur ce Mac, rien n’est enregistré. Mots de passe et terminaux ne sont pas lus. | Por um minuto após colar, lê só o trecho ditado e alguns caracteres ao redor. A comparação é feita neste Mac e nada é salvo. Senhas e terminais não são lidos.
版本 %@（%@） | 版本 %@（%@） | Version %@ (%@) | バージョン %@（%@） | Versión %@ (%@) | Version %@ (%@) | Versão %@ (%@)
不完整 | 不完整 | incomplete | 途中まで | incompleta | incomplète | incompleta
Sayfall 笔记 | Sayfall 筆記 | Sayfall Notes | Sayfall メモ | Notas de Sayfall | Notes Sayfall | Notas do Sayfall
笔记 | 筆記 | Notes | メモ | Notas | Notes | Notas
使用笔记 | 使用筆記 | Use Notes | メモを使う | Usar Notas | Utiliser Notes | Usar Notas
更改… | 更改… | Change… | 変更… | Cambiar… | Modifier… | Alterar…
停用笔记不会删除已有的文档。 | 停用筆記不會刪除已有的文件。 | Turning this off keeps your existing files. | オフにしても、保存済みのファイルは削除されません。 | Al desactivarlo se conservan los archivos existentes. | Les fichiers existants sont conservés après la désactivation. | Ao desativar, os arquivos existentes são mantidos.
在程序坞中显示图标 | 在 Dock 中顯示圖像 | Show icon in the Dock | Dock にアイコンを表示 | Mostrar el icono en el Dock | Afficher l’icône dans le Dock | Mostrar ícone no Dock
记一条笔记 | 記一條筆記 | New Note | メモを録音 | Nueva nota | Nouvelle note | Nova nota
隐藏 Sayfall | 隱藏 Sayfall | Hide Sayfall | Sayfall を非表示 | Ocultar Sayfall | Masquer Sayfall | Ocultar Sayfall
关闭窗口 | 關閉視窗 | Close Window | ウインドウを閉じる | Cerrar ventana | Fermer la fenêtre | Fechar janela
窗口 | 視窗 | Window | ウインドウ | Ventana | Fenêtre | Janela
最小化 | 縮到最小 | Minimize | しまう | Minimizar | Placer dans le Dock | Minimizar
说完存进当天的文档，不粘贴到其他应用。 | 說完存進當天的文件，不貼到其他 App。 | Saves what you say to a file for the day instead of pasting it. | 話した内容を貼り付けず、その日のファイルに保存します。 | Guarda lo que dices en el archivo del día, sin pegarlo en otras apps. | Enregistre vos paroles dans le fichier du jour, sans les coller ailleurs. | Salva o que você diz no arquivo do dia, sem colar em outros apps.
笔记快捷键 | 筆記快速鍵 | Notes shortcut | メモのショートカット | Atajo de Notas | Raccourci de Notes | Atalho de Notas
今天 | 今天 | Today | 今日 | Hoy | Aujourd’hui | Hoje
昨天 | 昨天 | Yesterday | 昨日 | Ayer | Hier | Ontem
1 条 | 1 條 | 1 note | 1 件 | 1 nota | 1 note | 1 nota
%@ 条 | %@ 條 | %@ notes | %@ 件 | %@ notas | %@ notes | %@ notas
搜索 | 搜尋 | Search | 検索 | Buscar | Rechercher | Buscar
清除搜索 | 清除搜尋 | Clear search | 検索を消去 | Borrar búsqueda | Effacer la recherche | Limpar busca
读不出来 | 讀不出來 | Unreadable | 読み取れません | Ilegible | Illisible | Ilegível
停止并保存 | 停止並儲存 | Stop and Save | 停止して保存 | Detener y guardar | Arrêter et enregistrer | Parar e salvar
记一条 | 記一條 | New Note | メモを録音 | Nueva nota | Nouvelle note | Nova nota
“%@” | 「%@」 | “%@” | 「%@」 | “%@” | “%@” | “%@”
返回搜索结果 | 返回搜尋結果 | Back to Results | 検索結果に戻る | Volver a los resultados | Retour aux résultats | Voltar aos resultados
有 1 个文件读不出来，没有查找。 | 有 1 個檔案讀不出來，沒有搜尋。 | 1 file could not be read and was skipped. | 1 個のファイルを読み取れず、検索しませんでした。 | No se pudo leer 1 archivo y se omitió. | 1 fichier illisible a été ignoré. | Não foi possível ler 1 arquivo, que foi ignorado.
有 %@ 个文件读不出来，没有查找。 | 有 %@ 個檔案讀不出來，沒有搜尋。 | %@ files could not be read and were skipped. | %@ 個のファイルを読み取れず、検索しませんでした。 | No se pudieron leer %@ archivos y se omitieron. | %@ fichiers illisibles ont été ignorés. | Não foi possível ler %@ arquivos, que foram ignorados.
找不到保存位置 | 找不到儲存位置 | Folder not found | 保存場所が見つかりません | No se encuentra la carpeta | Dossier introuvable | Pasta não encontrada
正在查找… | 正在搜尋… | Searching… | 検索中… | Buscando… | Recherche… | Buscando…
没有找到 | 沒有找到 | No results | 見つかりませんでした | Sin resultados | Aucun résultat | Nenhum resultado
只显示最近的 %@ 条 | 只顯示最近的 %@ 條 | Showing the latest %@ results | 新しい順に %@ 件のみ表示 | Solo se muestran los %@ más recientes | Seuls les %@ plus récents sont affichés | Mostrando só os %@ mais recentes
找到 1 条 | 找到 1 條 | 1 result | 1 件見つかりました | 1 resultado | 1 résultat | 1 resultado
找到 %@ 条 | 找到 %@ 條 | %@ results | %@ 件見つかりました | %@ resultados | %@ résultats | %@ resultados
这个文件读不出来 | 這個檔案讀不出來 | This file cannot be read | このファイルは読み取れません | No se puede leer este archivo | Ce fichier est illisible | Não é possível ler este arquivo
它不是 UTF-8 文字，Sayfall 不会改动它。 | 它不是 UTF-8 文字，Sayfall 不會改動它。 | It is not UTF-8 text. Sayfall will not change it. | UTF-8 のテキストではありません。Sayfall は変更しません。 | No es texto UTF-8. Sayfall no lo modificará. | Ce n’est pas du texte UTF-8. Sayfall ne le modifiera pas. | Não é texto UTF-8. O Sayfall não vai alterá-lo.
还没有记录 | 還沒有記錄 | No notes yet | メモはまだありません | Aún no hay notas | Aucune note pour l’instant | Ainda não há notas
在任何应用里按 %@ 说话，文字会出现在这里。 | 在任何 App 裡按 %@ 說話，文字會出現在這裡。 | Press %@ in any app and speak. The text appears here. | どのアプリでも %@ を押して話すと、ここに表示されます。 | Pulsa %@ en cualquier app y habla. El texto aparecerá aquí. | Appuyez sur %@ dans n’importe quelle app et parlez. Le texte apparaît ici. | Pressione %@ em qualquer app e fale. O texto aparece aqui.
点“记一条”说话，文字会出现在这里。 | 按「記一條」說話，文字會出現在這裡。 | Click “New Note” and speak. The text appears here. | 「メモを録音」をクリックして話すと、ここに表示されます。 | Haz clic en “Nueva nota” y habla. El texto aparecerá aquí. | Cliquez sur “Nouvelle note” et parlez. Le texte apparaît ici. | Clique em “Nova nota” e fale. O texto aparece aqui.
这一天没有记录 | 這一天沒有記錄 | No notes on this day | この日のメモはありません | No hay notas de este día | Aucune note ce jour-là | Nenhuma nota neste dia
标为完整 | 標為完整 | Mark as Complete | 完了にする | Marcar como completa | Marquer comme complète | Marcar como completa
删除这一条？ | 刪除這一條？ | Delete this note? | このメモを削除しますか？ | ¿Eliminar esta nota? | Supprimer cette note ? | Apagar esta nota?
已删除 1 条 | 已刪除 1 條 | 1 note deleted | 1 件削除しました | 1 nota eliminada | 1 note supprimée | 1 nota apagada
已删除 %@ 条 | 已刪除 %@ 條 | %@ notes deleted | %@ 件削除しました | %@ notas eliminadas | %@ notes supprimées | %@ notas apagadas
找不到保存位置。 | 找不到儲存位置。 | The folder was not found. | 保存場所が見つかりません。 | No se encuentra la carpeta. | Le dossier est introuvable. | A pasta não foi encontrada.
当天的文件读不出来。 | 當天的檔案讀不出來。 | The file for that day cannot be read. | その日のファイルを読み取れません。 | No se puede leer el archivo de ese día. | Le fichier de ce jour est illisible. | Não é possível ler o arquivo desse dia.
文件被其他软件改过。 | 檔案被其他軟體改過。 | Another app changed the file. | ほかのアプリがファイルを変更しました。 | Otra app modificó el archivo. | Une autre app a modifié le fichier. | Outro app alterou o arquivo.
文字里有没写完的代码块，后面的内容会被当成代码。 | 文字裡有沒寫完的程式碼區塊，後面的內容會被當成程式碼。 | A code block is not closed, so the text after it would become code. | 閉じていないコードブロックがあり、後の内容がコードとして扱われます。 | Hay un bloque de código sin cerrar, y lo que sigue se trataría como código. | Un bloc de code n’est pas fermé, la suite serait traitée comme du code. | Há um bloco de código sem fechar, e o texto seguinte seria tratado como código.
文件写不进去。请检查磁盘空间和文件夹权限。 | 檔案寫不進去。請檢查磁碟空間和檔案夾權限。 | The file could not be written. Check the disk space and folder permissions. | ファイルに書き込めません。空き容量とフォルダのアクセス権を確認してください。 | No se pudo escribir el archivo. Comprueba el espacio en disco y los permisos de la carpeta. | Impossible d’écrire le fichier. Vérifiez l’espace disque et les autorisations du dossier. | Não foi possível gravar o arquivo. Verifique o espaço em disco e as permissões da pasta.
不确定是否已存上，请对照文件。 | 不確定是否已存上，請對照檔案。 | It may have been saved already. Please check the file. | すでに保存された可能性があります。ファイルを確認してください。 | Puede que ya esté guardada. Comprueba el archivo. | Elle est peut-être déjà enregistrée. Vérifiez le fichier. | Talvez já tenha sido salva. Confira o arquivo.
这是修改后的文字，原来那条没有变动。 | 這是修改後的文字，原來那條沒有變動。 | This is your edited text. The original note was not changed. | これは編集後の文章です。元のメモは変わっていません。 | Este es el texto editado. La nota original no cambió. | Voici votre texte modifié. La note d’origine n’a pas changé. | Este é o texto editado. A nota original não mudou.
删除的内容没有放回原位。 | 刪除的內容沒有放回原位。 | The deleted note was not put back. | 削除したメモは元の場所に戻っていません。 | La nota eliminada no se restauró. | La note supprimée n’a pas été remise en place. | A nota apagada não foi restaurada.
1 条可能没有存上 | 1 條可能沒有存上 | 1 note may not be saved | 1 件が保存されていない可能性があります | 1 nota quizá no se guardó | 1 note n’est peut-être pas enregistrée | 1 nota talvez não tenha sido salva
1 条没有存上 | 1 條沒有存上 | 1 note not saved | 1 件が保存されていません | 1 nota sin guardar | 1 note non enregistrée | 1 nota não salva
退出 Sayfall 后，这条内容会丢失。 | 結束 Sayfall 後，這條內容會遺失。 | It will be lost when you quit Sayfall. | Sayfall を終了すると、この内容は失われます。 | Se perderá al salir de Sayfall. | Elle sera perdue si vous quittez Sayfall. | Ela será perdida ao encerrar o Sayfall.
加到末尾 | 加到末尾 | Add to End | 末尾に追加 | Añadir al final | Ajouter à la fin | Adicionar ao final
重试 | 重試 | Try Again | 再試行 | Reintentar | Réessayer | Tentar novamente
存到现在的位置 | 存到現在的位置 | Save to Current Folder | 現在の場所に保存 | Guardar en la carpeta actual | Enregistrer dans le dossier actuel | Salvar na pasta atual
放弃 | 放棄 | Discard | 破棄 | Descartar | Abandonner | Descartar
文件被其他软件改过 | 檔案被其他軟體改過 | Another app changed the file | ほかのアプリがファイルを変更しました | Otra app modificó el archivo | Une autre app a modifié le fichier | Outro app alterou o arquivo
修改没有存上 | 修改沒有存上 | Edit not saved | 編集が保存されていません | Cambios sin guardar | Modification non enregistrée | Edição não salva
你的修改还没有存上，文件没有变动。重新载入后，请再选一次要改的那条。 | 你的修改還沒有存上，檔案沒有變動。重新載入後，請再選一次要改的那條。 | Your edit is not saved and the file is unchanged. Reload, then choose the note again. | 編集はまだ保存されておらず、ファイルも変わっていません。再読み込みして、編集するメモを選び直してください。 | Tus cambios no se han guardado y el archivo sigue igual. Vuelve a cargarlo y elige la nota otra vez. | Votre modification n’est pas enregistrée et le fichier est inchangé. Rechargez-le, puis choisissez de nouveau la note. | Sua edição não foi salva e o arquivo não mudou. Recarregue e escolha a nota novamente.
重新载入 | 重新載入 | Reload | 再読み込み | Volver a cargar | Recharger | Recarregar
复制我的文字 | 拷貝我的文字 | Copy My Text | 自分の文章をコピー | Copiar mi texto | Copier mon texte | Copiar meu texto
放弃修改 | 放棄修改 | Discard Edit | 編集を破棄 | Descartar cambios | Abandonner la modification | Descartar edição
没有改动 | 沒有改動 | Nothing was changed | 変更していません | No se cambió nada | Rien n’a été modifié | Nada foi alterado
请再试一次。 | 請再試一次。 | Please try again. | もう一度お試しください。 | Inténtalo de nuevo. | Veuillez réessayer. | Tente novamente.
文件被其他软件改过，已重新载入。请再选一次要改的那条。 | 檔案被其他軟體改過，已重新載入。請再選一次要改的那條。 | Another app changed the file, so it was reloaded. Please choose the note again. | ほかのアプリがファイルを変更したため、再読み込みしました。メモを選び直してください。 | Otra app modificó el archivo y se ha vuelto a cargar. Elige la nota otra vez. | Une autre app a modifié le fichier, il a été rechargé. Choisissez de nouveau la note. | Outro app alterou o arquivo, que foi recarregado. Escolha a nota novamente.
开始使用笔记 | 開始使用筆記 | Start Using Notes | メモを使い始める | Empezar a usar Notas | Commencer à utiliser Notes | Começar a usar Notas
按 %@ 说话，文字会存进当天的文档，不会粘贴到其他应用。录音不保存。 | 按 %@ 說話，文字會存進當天的文件，不會貼到其他 App。錄音不儲存。 | Press %@ and speak. The text is saved to a file for the day and not pasted into other apps. Audio is not kept. | %@ を押して話すと、その日のファイルに保存され、ほかのアプリには貼り付けられません。録音は保存しません。 | Pulsa %@ y habla. El texto se guarda en el archivo del día y no se pega en otras apps. El audio no se conserva. | Appuyez sur %@ et parlez. Le texte est enregistré dans le fichier du jour et n’est pas collé ailleurs. L’audio n’est pas conservé. | Pressione %@ e fale. O texto é salvo no arquivo do dia e não é colado em outros apps. O áudio não é guardado.
文件没有加密。如果选择会同步的文件夹，内容也会上传到对应的云服务。 | 檔案沒有加密。如果選擇會同步的檔案夾，內容也會上傳到對應的雲端服務。 | Files are not encrypted. In a synced folder, they are also uploaded to that cloud service. | ファイルは暗号化されません。同期フォルダを選ぶと、内容はそのクラウドにもアップロードされます。 | Los archivos no están cifrados. Si eliges una carpeta sincronizada, también se subirán a ese servicio en la nube. | Les fichiers ne sont pas chiffrés. Dans un dossier synchronisé, ils sont aussi envoyés vers ce service cloud. | Os arquivos não são criptografados. Em uma pasta sincronizada, eles também são enviados para esse serviço de nuvem.
没有开启辅助功能权限时也能记，但 Sayfall 无法识别密码框，请不要在输入密码时使用。 | 沒有開啟輔助使用權限時也能記，但 Sayfall 無法辨識密碼欄位，請不要在輸入密碼時使用。 | Notes also work without Accessibility access, but Sayfall cannot recognize password fields then. Do not use it while entering a password. | アクセシビリティがオフでも使えますが、パスワード欄を認識できません。パスワードの入力中は使わないでください。 | Notas funciona sin el permiso de Accesibilidad, pero Sayfall no puede reconocer los campos de contraseña. No lo uses al escribir una contraseña. | Notes fonctionne sans l’accès Accessibilité, mais Sayfall ne reconnaît alors pas les champs de mot de passe. Ne l’utilisez pas pendant la saisie d’un mot de passe. | Notas funciona sem a permissão de Acessibilidade, mas o Sayfall não reconhece campos de senha. Não use ao digitar uma senha.
无法使用这个文件夹，请换一个。 | 無法使用這個檔案夾，請換一個。 | This folder cannot be used. Please choose another one. | このフォルダは使えません。別のフォルダを選んでください。 | No se puede usar esta carpeta. Elige otra. | Ce dossier ne peut pas être utilisé. Choisissez-en un autre. | Não é possível usar esta pasta. Escolha outra.
暂不使用 | 暫不使用 | Not Now | 今はしない | Ahora no | Pas maintenant | Agora não
选择 | 選擇 | Choose | 選択 | Elegir | Choisir | Escolher
已有的文档留在原来的位置。笔记和搜索只显示新位置里的内容。文件没有加密，会同步的文件夹会上传内容。 | 已有的文件留在原來的位置。筆記和搜尋只顯示新位置裡的內容。檔案沒有加密，會同步的檔案夾會上傳內容。 | Existing files stay where they are. Notes and search only show the new folder. Files are not encrypted, and a synced folder uploads them. | 既存のファイルは元の場所に残り、メモと検索には新しい場所の内容だけが表示されます。ファイルは暗号化されず、同期フォルダではアップロードされます。 | Los archivos existentes se quedan donde están. Notas y la búsqueda solo muestran la carpeta nueva. Los archivos no están cifrados y una carpeta sincronizada los sube. | Les fichiers existants restent où ils sont. Notes et la recherche n’affichent que le nouveau dossier. Les fichiers ne sont pas chiffrés et un dossier synchronisé les envoie en ligne. | Os arquivos existentes ficam onde estão. Notas e a busca mostram só a nova pasta. Os arquivos não são criptografados, e uma pasta sincronizada os envia.
请先在笔记窗口里处理正在修改的内容，再更换位置。 | 請先在筆記視窗裡處理正在修改的內容，再更換位置。 | Finish the open edit in the Notes window first, then change the folder. | 先にメモのウインドウで編集中の内容を処理してから、場所を変更してください。 | Termina primero la edición abierta en la ventana de Notas y luego cambia la carpeta. | Terminez d’abord la modification en cours dans la fenêtre Notes, puis changez de dossier. | Termine primeiro a edição aberta na janela de Notas e depois altere a pasta.
个人文件夹 | 個人檔案夾 | Home | ホーム | Inicio | Départ | Início
无法注册 %@，请换一个快捷键。也可以从菜单或笔记窗口开始。 | 無法註冊 %@，請換一個快速鍵。也可以從選單或筆記視窗開始。 | %@ is not available. Choose another shortcut, or start from the menu or the Notes window. | %@ は使えません。別のショートカットを選ぶか、メニューまたはメモのウインドウから始めてください。 | %@ no está disponible. Elige otro atajo o empieza desde el menú o la ventana de Notas. | %@ n’est pas disponible. Choisissez un autre raccourci, ou démarrez depuis le menu ou la fenêtre Notes. | %@ não está disponível. Escolha outro atalho ou comece pelo menu ou pela janela de Notas.
⚠︎ 有 %@ 条笔记没存上… | ⚠︎ 有 %@ 條筆記沒存上… | ⚠︎ Notes Not Saved: %@… | ⚠︎ 保存されていないメモ %@ 件… | ⚠︎ Notas sin guardar: %@… | ⚠︎ Notes non enregistrées (%@)… | ⚠︎ Notas não salvas: %@…
打开笔记… | 打開筆記… | Open Notes… | メモを開く… | Abrir Notas… | Ouvrir Notes… | Abrir Notas…
密码框中不能记录 | 密碼欄位中不能記錄 | Notes are off in password fields | パスワード欄ではメモを録音できません | Notas no funciona en campos de contraseña | Notes est désactivé dans les champs de mot de passe | Notas não funciona em campos de senha
松开后保存 | 放開後儲存 | release to save | 離すと保存 | suelta para guardar | relâchez pour enregistrer | solte para salvar
菜单栏的“停止并保存” | 選單列的「停止並儲存」 | “Stop and Save” in the menu bar | メニューバーの「停止して保存」 | “Detener y guardar” en la barra de menús | “Arrêter et enregistrer” dans la barre des menus | “Parar e salvar” na barra de menus
没有存上，可在笔记里重试 | 沒有存上，可在筆記裡重試 | Not saved. Try again in Notes. | 保存できませんでした。メモで再試行できます | No se guardó. Reinténtalo en Notas. | Non enregistré. Réessayez dans Notes. | Não foi salvo. Tente novamente em Notas.
已记下，内容不完整 | 已記下，內容不完整 | Saved, but incomplete | 保存しました（途中まで） | Guardada, pero incompleta | Enregistrée, mais incomplète | Salva, mas incompleta
已记下 | 已記下 | Saved | 保存しました | Guardada | Enregistrée | Salva
还有笔记没有存上 | 還有筆記沒有存上 | Some notes are not saved | 保存されていないメモがあります | Hay notas sin guardar | Des notes ne sont pas enregistrées | Há notas não salvas
现在退出，这些内容会丢失。 | 現在結束，這些內容會遺失。 | They will be lost if you quit now. | 今終了すると、これらの内容は失われます。 | Se perderán si sales ahora. | Elles seront perdues si vous quittez maintenant. | Elas serão perdidas se você encerrar agora.
返回笔记 | 返回筆記 | Back to Notes | メモに戻る | Volver a Notas | Retour à Notes | Voltar às Notas
仍然退出 | 仍然結束 | Quit Anyway | 終了する | Salir de todos modos | Quitter quand même | Encerrar mesmo assim
回车保存 · ⇧ 回车换行 · Esc 放弃 | 按 Return 儲存 · ⇧ Return 換行 · Esc 放棄 | Return saves · ⇧ Return adds a line · Esc cancels | Returnで保存 · ⇧ Returnで改行 · Escで取消 | Retorno guarda · ⇧ Retorno añade una línea · Esc cancela | Retour enregistre · ⇧ Retour ajoute une ligne · Échap annule | Return salva · ⇧ Return quebra a linha · Esc cancela
内容为空，已保留原文 | 內容為空，已保留原文 | Empty text was not saved. The note is unchanged. | 空のため保存せず、元の文章を残しました | El texto estaba vacío. La nota no ha cambiado. | Le texte était vide. La note reste inchangée. | O texto estava vazio. A nota não mudou.
内容已经清空，下面是原来的文字。 | 內容已經清空，下面是原來的文字。 | The text is empty now. This is what the note said. | 文章が空になっています。元の文章は次のとおりです。 | El texto está vacío. Esto es lo que decía la nota. | Le texte est vide. Voici ce que disait la note. | O texto está vazio. Isto é o que a nota dizia.
继续编辑 | 繼續編輯 | Keep Editing | 編集を続ける | Seguir editando | Continuer la modification | Continuar editando
“## 时:分”这样的一行会变成新的一条。请修改这一行，或在前面加反斜杠。 | 「## 時:分」這樣的一行會變成新的一條。請修改這一行，或在前面加反斜線。 | A line like “## 09:12” would become a new note. Change that line or put a backslash in front of it. | 「## 09:12」のような行は新しいメモになります。その行を変更するか、先頭にバックスラッシュを付けてください。 | Una línea como «## 09:12» se convertiría en otra nota. Cambia esa línea o pon una barra invertida delante. | Une ligne comme « ## 09:12 » deviendrait une nouvelle note. Modifiez-la ou ajoutez une barre oblique inverse devant. | Uma linha como “## 09:12” viraria outra nota. Mude essa linha ou coloque uma barra invertida antes dela.
已完成 | 已完成 | Done | 完了 | Hecho | Terminé | Concluído
未完成 | 未完成 | Not done | 未完了 | Sin hacer | À faire | Não concluído
首页 | 首頁 | Home | ホーム | Inicio | Accueil | Início
转录 | 轉錄 | Transcribe | 文字起こし | Transcribir | Transcrire | Transcrever
转录音频 | 轉錄音訊 | Transcribe Audio | 音声の文字起こし | Transcribir audio | Transcrire l’audio | Transcrever áudio
转录音频… | 轉錄音訊… | Transcribe Audio… | 音声の文字起こし… | Transcribir audio… | Transcrire l’audio… | Transcrever áudio…
打开 Sayfall… | 打開 Sayfall… | Open Sayfall… | Sayfall を開く… | Abrir Sayfall… | Ouvrir Sayfall… | Abrir Sayfall…
显示导航 | 顯示導覽 | Show Navigation | ナビゲーションを表示 | Mostrar navegación | Afficher la navigation | Mostrar navegação
隐藏导航 | 隱藏導覽 | Hide Navigation | ナビゲーションを隠す | Ocultar navegación | Masquer la navigation | Ocultar navegação
显示列表 | 顯示列表 | Show List | リストを表示 | Mostrar lista | Afficher la liste | Mostrar lista
隐藏列表 | 隱藏列表 | Hide List | リストを隠す | Ocultar lista | Masquer la liste | Ocultar lista
松开鼠标，转录这个音频 | 放開滑鼠，轉錄這個音訊 | Release to transcribe this file | マウスを離すと、この音声を文字起こしします | Suelta para transcribir este archivo | Relâchez pour transcrire ce fichier | Solte para transcrever este arquivo
松开鼠标，转录这些音频 | 放開滑鼠，轉錄這些音訊 | Release to transcribe these files | マウスを離すと、これらの音声を文字起こしします | Suelta para transcribir estos archivos | Relâchez pour transcrire ces fichiers | Solte para transcrever estes arquivos
保存什么？ | 儲存什麼？ | What is saved? | 何が保存されますか？ | ¿Qué se guarda? | Qu’est-ce qui est enregistré ? | O que é salvo?
新建转录 | 新增轉錄 | New Transcript | 新しい文字起こし | Nueva transcripción | Nouvelle transcription | Nova transcrição
把音频或视频拖到这里，马上开始 | 把音訊或影片拖到這裡，馬上開始 | Drop audio or video here to start | 音声や動画をここにドロップすると始まります | Suelta aquí audio o vídeo para empezar | Déposez de l’audio ou une vidéo ici pour commencer | Solte áudio ou vídeo aqui para começar
可以一次拖多个 | 可以一次拖多個 | Several at once is fine | 複数まとめて追加できます | Puedes soltar varios a la vez | Plusieurs à la fois possibles | Pode soltar vários de uma vez
选择文件… | 選擇檔案… | Choose Files… | ファイルを選択… | Elegir archivos… | Choisir des fichiers… | Escolher arquivos…
这里只能放音频或视频文件。 | 這裡只能放音訊或影片檔案。 | Only audio and video files can be added here. | ここに追加できるのは音声と動画のファイルだけです。 | Aquí solo se pueden añadir archivos de audio y vídeo. | Seuls des fichiers audio et vidéo peuvent être ajoutés ici. | Aqui só dá para adicionar arquivos de áudio e vídeo.
转录需要先下载识别模型。 | 轉錄需要先下載辨識模型。 | Transcribing needs a speech model. Download one first. | 文字起こしには認識モデルが必要です。先にダウンロードしてください。 | Para transcribir hace falta un modelo de voz. Descarga uno primero. | La transcription nécessite un modèle vocal. Téléchargez-en un d’abord. | Para transcrever é preciso um modelo de voz. Baixe um primeiro.
继续转录需要先下载识别模型。已转出的文字还在。 | 繼續轉錄需要先下載辨識模型。已轉出的文字還在。 | Download a speech model to continue. The text so far is kept. | 続けるには認識モデルをダウンロードしてください。ここまでの文字は残っています。 | Descarga un modelo de voz para continuar. El texto hecho hasta ahora se conserva. | Téléchargez un modèle vocal pour continuer. Le texte déjà transcrit est conservé. | Baixe um modelo de voz para continuar. O texto feito até agora foi mantido.
打开“模型”页 | 打開「模型」頁 | Open Models | 「モデル」を開く | Abrir «Modelos» | Ouvrir « Modèles » | Abrir “Modelos”
现在用的是 %@。中英文混着说时可能漏句，建议换成 Qwen3-ASR。 | 現在用的是 %@。中英文混著說時可能漏句，建議換成 Qwen3-ASR。 | You are using %@. It may skip sentences when Chinese and English are mixed. Qwen3-ASR is better for that. | 現在は %@ を使っています。中国語と英語が混ざると文が抜けることがあります。その場合は Qwen3-ASR をおすすめします。 | Estás usando %@. Puede saltarse frases si se mezclan chino e inglés. Para eso es mejor Qwen3-ASR. | Vous utilisez %@. Il peut omettre des phrases quand le chinois et l’anglais sont mélangés. Qwen3-ASR convient mieux. | Você está usando %@. Ele pode pular frases quando chinês e inglês se misturam. O Qwen3-ASR é melhor nesse caso.
等待中 | 等待中 | Waiting | 待機中 | En espera | En attente | Na fila
待开始 | 待開始 | Not started | 未開始 | Sin empezar | Pas commencé | Não iniciado
正在转录 | 正在轉錄 | Transcribing | 文字起こし中 | Transcribiendo | Transcription | Transcrevendo
正在整理断句 | 正在整理斷句 | Tidying punctuation | 句読点を整えています | Ajustando la puntuación | Ajustement de la ponctuation | Ajustando a pontuação
没有转完 | 沒有轉完 | Unfinished | 未完了 | Sin terminar | Inachevé | Incompleto
继续转录 | 繼續轉錄 | Continue | 文字起こしを続ける | Continuar | Continuer | Continuar
将由 %@ 转录 | 將由 %@ 轉錄 | Will be transcribed by %@ | %@ で文字起こしします | Se transcribirá con %@ | Sera transcrit par %@ | Será transcrito pela %@
更换… | 更換… | Change… | 変更… | Cambiar… | Changer… | Trocar…
本机 | 本機 | On This Mac | この Mac | En este Mac | Sur ce Mac | Neste Mac
第三方 | 第三方 | Online | 外部 | En línea | En ligne | Online
用 %@ 转录音频？ | 用 %@ 轉錄音訊？ | Transcribe with %@? | %@ で文字起こししますか？ | ¿Transcribir con %@? | Transcrire avec %@ ? | Transcrever com a %@?
使用 %@ | 使用 %@ | Use %@ | %@ を使う | Usar %@ | Utiliser %@ | Usar %@
以后新加的音频会分段上传到 %@，按时长收费。 | 以後新增的音訊會分段上傳到 %@，按時長收費。 | Audio you add from now on is uploaded to %@ in parts and billed by length. | 今後追加する音声は分割して %@ に送信され、長さに応じて料金がかかります。 | El audio que añadas a partir de ahora se subirá por partes a %@ y se cobra por duración. | L’audio ajouté désormais est envoyé par morceaux à %@ et facturé à la durée. | O áudio adicionado a partir de agora é enviado em partes à %@ e cobrado por duração.
音频会分段上传到 %@ 转录，不改动原文件。文字会留在列表里，直到你删除。应用不复制音频，只记住它的位置。系统备份里可能还有已删除的文字。 | 音訊會分段上傳到 %@ 轉錄，不改動原檔案。文字會留在列表裡，直到你刪除。應用程式不複製音訊，只記住它的位置。系統備份裡可能還有已刪除的文字。 | Audio is uploaded to %@ in parts, and the original file is not changed. The text stays in the list until you delete it. Sayfall does not copy the audio, it only remembers where it is. System backups may still hold deleted text. | 音声は分割して %@ に送信します。元のファイルは変更しません。文字は削除するまで一覧に残ります。音声はコピーせず、場所だけを覚えます。削除した文字がシステムのバックアップに残っていることがあります。 | El audio se sube por partes a %@ y el archivo original no cambia. El texto queda en la lista hasta que lo elimines. Sayfall no copia el audio, solo recuerda dónde está. Las copias de seguridad del sistema pueden conservar texto eliminado. | L’audio est envoyé par morceaux à %@, le fichier d’origine n’est pas modifié. Le texte reste dans la liste jusqu’à sa suppression. Sayfall ne copie pas l’audio et retient seulement son emplacement. Les sauvegardes du système peuvent encore contenir du texte supprimé. | O áudio é enviado em partes à %@ e o arquivo original não muda. O texto fica na lista até você excluir. O Sayfall não copia o áudio, só lembra onde ele está. Os backups do sistema ainda podem conter textos excluídos.
%@ 余额不足，充值后可以继续转录 | %@ 餘額不足，儲值後可以繼續轉錄 | Not enough %@ credit. Top up to continue. | %@ の残高が足りません。チャージすると続けられます | Saldo insuficiente en %@. Recarga para continuar. | Crédit %@ insuffisant. Rechargez pour continuer. | Saldo insuficiente na %@. Recarregue para continuar.
%@ 密钥无效，请更换 | %@ 金鑰無效，請更換 | The %@ key is not valid. Change it. | %@ のキーが無効です。変更してください | La clave de %@ no es válida. Cámbiala. | La clé %@ n’est pas valide. Changez-la. | A chave da %@ não é válida. Troque-a.
没有网络，连上后可以继续转录 | 沒有網路，連上後可以繼續轉錄 | No connection. Continue when you are online again. | ネットワークに接続していません。接続すると続けられます | Sin conexión. Continúa cuando vuelvas a tenerla. | Pas de connexion. Continuez une fois reconnecté. | Sem conexão. Continue quando estiver online.
%@ 暂时没有回应，请稍后再试 | %@ 暫時沒有回應，請稍後再試 | %@ is not responding. Try again later. | %@ から応答がありません。後でもう一度お試しください | %@ no responde. Inténtalo más tarde. | %@ ne répond pas. Réessayez plus tard. | A %@ não está respondendo. Tente mais tarde.
没有存上 | 沒有存上 | Not saved | 未保存 | Sin guardar | Non enregistré | Não salvo
有 %@ 份读不出来，文件已保留。 | 有 %@ 份讀不出來，檔案已保留。 | Could not read %@. The files were kept. | %@ 件を読み込めません。ファイルは残してあります。 | No se pudieron leer %@. Los archivos se conservan. | Illisibles : %@. Les fichiers sont conservés. | Não foi possível ler %@. Os arquivos foram mantidos.
删除… | 刪除… | Delete… | 削除… | Eliminar… | Supprimer… | Excluir…
听写时暂停后续处理 | 聽寫時暫停後續處理 | Pauses while you dictate | 音声入力中は一時停止します | Se pausa mientras dictas | En pause pendant la dictée | Pausa enquanto você dita
文字会自动保存 | 文字會自動儲存 | The text is saved automatically | 文字は自動で保存されます | El texto se guarda automáticamente | Le texte est enregistré automatiquement | O texto é salvo automaticamente
停止 | 停止 | Stop | 停止 | Detener | Arrêter | Parar
继续 | 繼續 | Continue | 続ける | Continuar | Continuer | Continuar
开始 | 開始 | Start | 開始 | Empezar | Commencer | Começar
导出… | 匯出… | Export… | 書き出す… | Exportar… | Exporter… | Exportar…
没有识别出文字。 | 沒有辨識出文字。 | No words were recognized. | 文字は認識されませんでした。 | No se reconoció ninguna palabra. | Aucun mot reconnu. | Nenhuma palavra foi reconhecida.
马上开始。 | 馬上開始。 | Starting shortly. | まもなく始まります。 | Empieza enseguida. | Commence dans un instant. | Começa em instantes.
前面还有 %@ 个，轮到时自动开始。 | 前面還有 %@ 個，輪到時自動開始。 | Files ahead: %@. This one starts by itself. | 前に %@ 件あります。順番が来たら自動で始まります。 | Archivos por delante: %@. Empezará solo. | Fichiers avant celui-ci : %@. Il commencera tout seul. | Arquivos na frente: %@. Este começa sozinho.
上次退出时还没有开始。 | 上次結束時還沒有開始。 | Not started yet when Sayfall was quit. | 前回の終了時には始まっていませんでした。 | Aún no había empezado al salir de Sayfall. | Pas encore commencé à la fermeture de Sayfall. | Ainda não tinha começado quando o Sayfall foi encerrado.
和另外 %@ 个一起开始 | 和另外 %@ 個一起開始 | Start with %@ More | 他の %@ 件も一緒に開始 | Empezar con %@ más | Commencer avec %@ de plus | Começar com mais %@
读不出声音。文件可能已损坏、受版权保护，或格式不支持。 | 讀不出聲音。檔案可能已損壞、受版權保護，或格式不支援。 | The sound cannot be read. The file may be damaged, protected or in an unsupported format. | 音声を読み込めません。ファイルが壊れているか、保護されているか、対応していない形式の可能性があります。 | No se puede leer el sonido. El archivo puede estar dañado, protegido o en un formato no compatible. | Impossible de lire le son. Le fichier est peut-être endommagé, protégé ou dans un format non pris en charge. | Não foi possível ler o som. O arquivo pode estar danificado, protegido ou em um formato não compatível.
上次退出时停在 %@。 | 上次結束時停在 %@。 | Stopped at %@ when Sayfall was quit. | 前回の終了時に %@ で止まりました。 | Se detuvo en %@ al salir de Sayfall. | Arrêté à %@ à la fermeture de Sayfall. | Parou em %@ quando o Sayfall foi encerrado.
只转到 %@，后面还没有转。 | 只轉到 %@，後面還沒有轉。 | Transcribed up to %@. The rest is not done yet. | %@ まで文字にしました。残りはまだです。 | Transcrito hasta %@. Falta el resto. | Transcrit jusqu’à %@. Le reste n’est pas encore fait. | Transcrito até %@. O resto ainda falta.
识别模型已改成 %@，这份录音暂停在 %@。 | 辨識模型已改成 %@，這份錄音暫停在 %@。 | The model was changed to %@. This recording is paused at %@. | 認識モデルが %@ に変わりました。この録音は %@ で一時停止しています。 | El modelo cambió a %@. Esta grabación está en pausa en %@. | Le modèle est maintenant %@. Cet enregistrement est en pause à %@. | O modelo mudou para %@. Esta gravação está pausada em %@.
用原来的模型继续 | 用原來的模型繼續 | Continue with the Old Model | 元のモデルで続ける | Continuar con el modelo anterior | Continuer avec l’ancien modèle | Continuar com o modelo anterior
到这里为止 | 到這裡為止 | Leave It Here | ここまでにする | Dejarlo aquí | En rester là | Parar por aqui
原来的识别模型不在了，不能接着转。已转出的文字还在。 | 原來的辨識模型不在了，不能接著轉。已轉出的文字還在。 | The model used before is gone, so this cannot continue. The text so far is kept. | 使っていた認識モデルがないため、続けられません。ここまでの文字は残っています。 | El modelo usado ya no está, así que no se puede continuar. El texto hecho hasta ahora se conserva. | Le modèle utilisé n’est plus là, impossible de continuer. Le texte déjà transcrit est conservé. | O modelo usado não existe mais, então não dá para continuar. O texto feito até agora foi mantido.
重新转录 | 重新轉錄 | Transcribe Again | もう一度文字起こし | Transcribir de nuevo | Transcrire à nouveau | Transcrever de novo
原来的音频已移走或删除。文字还能看、复制和导出，不能重试识别。 | 原來的音訊已移走或刪除。文字還能看、拷貝和匯出，不能重試辨識。 | The audio was moved or deleted. You can still read, copy and export the text, but not transcribe again. | 元の音声は移動または削除されています。文字の表示、コピー、書き出しはできますが、認識はやり直せません。 | El audio se movió o se eliminó. Puedes leer, copiar y exportar el texto, pero no volver a transcribir. | L’audio a été déplacé ou supprimé. Vous pouvez lire, copier et exporter le texte, mais pas retranscrire. | O áudio foi movido ou excluído. Você ainda pode ler, copiar e exportar o texto, mas não transcrever de novo.
再找一次 | 再找一次 | Look Again | もう一度探す | Buscar otra vez | Chercher à nouveau | Procurar de novo
原来的音频已经变成另一个文件，不能接着转。已转出的文字还在。 | 原來的音訊已經變成另一個檔案，不能接著轉。已轉出的文字還在。 | The audio is a different file now, so this cannot continue. The text so far is kept. | 音声が別のファイルに変わっているため、続けられません。ここまでの文字は残っています。 | El audio es ahora otro archivo, así que no se puede continuar. El texto hecho hasta ahora se conserva. | L’audio est maintenant un autre fichier, impossible de continuer. Le texte déjà transcrit est conservé. | O áudio agora é outro arquivo, então não dá para continuar. O texto feito até agora foi mantido.
音频从 %@ 起读不出来，文件可能已损坏。 | 音訊從 %@ 起讀不出來，檔案可能已損壞。 | The audio cannot be read from %@ on. The file may be damaged. | %@ 以降の音声を読み込めません。ファイルが壊れている可能性があります。 | El audio no se puede leer a partir de %@. El archivo puede estar dañado. | L’audio est illisible à partir de %@. Le fichier est peut-être endommagé. | Não foi possível ler o áudio a partir de %@. O arquivo pode estar danificado.
识别连续出错，停在 %@。可以稍后继续，或换一个识别模型。 | 辨識連續出錯，停在 %@。可以稍後繼續，或換一個辨識模型。 | Recognition kept failing and stopped at %@. Continue later or choose another model. | 認識の失敗が続いたため %@ で止まりました。後で続けるか、別のモデルを選んでください。 | El reconocimiento falló varias veces y se detuvo en %@. Continúa más tarde o elige otro modelo. | La reconnaissance a échoué plusieurs fois et s’est arrêtée à %@. Continuez plus tard ou choisissez un autre modèle. | O reconhecimento falhou várias vezes e parou em %@. Continue mais tarde ou escolha outro modelo.
%@ 以后的文字还没有存上，磁盘可能满了。转录已暂停。 | %@ 以後的文字還沒有存上，磁碟可能滿了。轉錄已暫停。 | The text after %@ is not saved. The disk may be full. Transcribing is paused. | %@ 以降の文字が保存されていません。ディスクがいっぱいの可能性があります。文字起こしは一時停止しています。 | El texto posterior a %@ no se ha guardado. El disco puede estar lleno. La transcripción está en pausa. | Le texte après %@ n’est pas enregistré. Le disque est peut-être plein. La transcription est en pause. | O texto depois de %@ não foi salvo. O disco pode estar cheio. A transcrição está pausada.
没有存上，请检查磁盘空间。 | 沒有存上，請檢查磁碟空間。 | Not saved. Check the free disk space. | 保存できませんでした。ディスクの空き容量を確認してください。 | No se guardó. Comprueba el espacio en disco. | Non enregistré. Vérifiez l’espace disque. | Não foi salvo. Verifique o espaço em disco.
有声音，但没有识别出文字 | 有聲音，但沒有辨識出文字 | There is sound here, but no words were recognized | 音はありますが、文字は認識されませんでした | Hay sonido, pero no se reconocieron palabras | Il y a du son, mais aucun mot reconnu | Há som, mas nenhuma palavra foi reconhecida
这一段没有转出来 | 這一段沒有轉出來 | This part was not transcribed | この部分は文字にできませんでした | Esta parte no se transcribió | Cette partie n’a pas été transcrite | Esta parte não foi transcrita
这一段没有识别完 | 這一段沒有辨識完 | This part is incomplete | この部分は途中までです | Esta parte está incompleta | Cette partie est incomplète | Esta parte está incompleta
正在重试… | 正在重試… | Trying again… | 再試行中… | Reintentando… | Nouvel essai… | Tentando de novo…
还是没有转出来。 | 還是沒有轉出來。 | It still could not be transcribed. | やはり文字にできませんでした。 | Sigue sin poder transcribirse. | Toujours impossible à transcrire. | Ainda não foi possível transcrever.
找不到原来的音频，不能重试。 | 找不到原來的音訊，不能重試。 | The audio was not found, so this cannot be tried again. | 元の音声が見つからないため、再試行できません。 | No se encontró el audio, así que no se puede reintentar. | Audio introuvable, impossible de réessayer. | O áudio não foi encontrado, então não dá para tentar de novo.
原来的识别模型不在了，不能重试。 | 原來的辨識模型不在了，不能重試。 | The model used before is gone, so this cannot be tried again. | 使っていた認識モデルがないため、再試行できません。 | El modelo usado ya no está, así que no se puede reintentar. | Le modèle utilisé n’est plus là, impossible de réessayer. | O modelo usado não existe mais, então não dá para tentar de novo.
加入词库… | 加入詞庫… | Add to Dictionary… | 辞書に追加… | Añadir al diccionario… | Ajouter au dictionnaire… | Adicionar ao dicionário…
重新套用词库 | 重新套用詞庫 | Apply Dictionary Again | 辞書をもう一度適用 | Aplicar el diccionario de nuevo | Réappliquer le dictionnaire | Aplicar o dicionário de novo
把“%@”改成 | 把「%@」改成 | Change “%@” to | 「%@」を次に変更： | Cambiar «%@» por | Remplacer « %@ » par | Trocar “%@” por
正确写法 | 正確寫法 | Correct spelling | 正しい表記 | Escritura correcta | Orthographe correcte | Escrita correta
这份将修改 %@ 处 | 這份將修改 %@ 處 | Changes in this transcript: %@ | この文字起こしの変更箇所：%@ | Cambios en esta transcripción: %@ | Changements dans cette transcription : %@ | Mudanças nesta transcrição: %@
以后的听写和转录也会这样改。有一处不该改，就点取消。 | 以後的聽寫和轉錄也會這樣改。有一處不該改，就按取消。 | Later dictations and transcripts change the same way. If any place here is wrong, cancel. | 今後の音声入力と文字起こしも同じように変わります。変えたくない箇所があれば、キャンセルしてください。 | Los próximos dictados y transcripciones cambiarán igual. Si algún cambio no es correcto, cancela. | Les prochaines dictées et transcriptions changeront de la même façon. Si un changement est faux, annulez. | Os próximos ditados e transcrições mudarão do mesmo jeito. Se alguma mudança estiver errada, cancele.
词库改过了。继续之前，已转出的文字要改 %@ 处。 | 詞庫改過了。繼續之前，已轉出的文字要改 %@ 處。 | The dictionary has changed. To continue, the text so far is updated in these places: %@. | 辞書が変わりました。続ける前に、ここまでの文字を %@ か所変更します。 | El diccionario ha cambiado. Para continuar, el texto anterior cambia en estos lugares: %@. | Le dictionnaire a changé. Pour continuer, le texte déjà transcrit change à ces endroits : %@. | O dicionário mudou. Para continuar, o texto feito até agora muda nestes lugares: %@.
按现在的词库，这份要改 %@ 处。 | 按現在的詞庫，這份要改 %@ 處。 | With the current dictionary, places to change: %@. | 現在の辞書では、%@ か所が変わります。 | Con el diccionario actual, lugares que cambian: %@. | Avec le dictionnaire actuel, endroits à changer : %@. | Com o dicionário atual, lugares que mudam: %@.
套用 | 套用 | Apply | 適用 | Aplicar | Appliquer | Aplicar
内容有变化，请再看一遍。 | 內容有變化，請再看一遍。 | Something changed. Please check again. | 内容が変わりました。もう一度確認してください。 | Algo ha cambiado. Revísalo otra vez. | Quelque chose a changé. Vérifiez à nouveau. | Algo mudou. Confira de novo.
和现在的词库一致，没有要改的。 | 和現在的詞庫一致，沒有要改的。 | It already matches the current dictionary. | 現在の辞書と一致しています。変更はありません。 | Ya coincide con el diccionario actual. | Déjà conforme au dictionnaire actuel. | Já está de acordo com o dicionário atual.
已保存，这份改了 %@ 处。 | 已儲存，這份改了 %@ 處。 | Saved. Places changed here: %@. | 保存しました。%@ か所を変更しました。 | Guardado. Lugares cambiados: %@. | Enregistré. Endroits modifiés : %@. | Salvo. Lugares alterados: %@.
这份的修改没有存上。 | 這份的修改沒有存上。 | The changes to this transcript were not saved. | この文字起こしの変更は保存されていません。 | Los cambios de esta transcripción no se guardaron. | Les changements de cette transcription n’ont pas été enregistrés. | As mudanças desta transcrição não foram salvas.
“%@”已加入词库，但这份的修改没有存上。 | 「%@」已加入詞庫，但這份的修改沒有存上。 | “%@” is in the dictionary, but the changes to this transcript were not saved. | 「%@」は辞書に追加しましたが、この文字起こしの変更は保存されていません。 | «%@» está en el diccionario, pero los cambios de esta transcripción no se guardaron. | « %@ » est dans le dictionnaire, mais les changements de cette transcription n’ont pas été enregistrés. | “%@” está no dicionário, mas as mudanças desta transcrição não foram salvas.
词库没有存上，这份也没有改动。 | 詞庫沒有存上，這份也沒有改動。 | The dictionary could not be saved. Nothing was changed here either. | 辞書を保存できませんでした。この文字起こしも変更していません。 | No se pudo guardar el diccionario. Aquí tampoco se cambió nada. | Impossible d’enregistrer le dictionnaire. Rien n’a changé ici non plus. | Não foi possível salvar o dicionário. Nada mudou aqui também.
词库现在是关着的。打开后才能加入词条。 | 詞庫現在是關著的。打開後才能加入詞條。 | The dictionary is off. Turn it on to add entries. | 辞書がオフです。追加するにはオンにしてください。 | El diccionario está desactivado. Actívalo para añadir entradas. | Le dictionnaire est désactivé. Activez-le pour ajouter des entrées. | O dicionário está desativado. Ative-o para adicionar entradas.
打开“词库”设置 | 打開「詞庫」設定 | Open Dictionary Settings | 辞書の設定を開く | Abrir ajustes del diccionario | Ouvrir les réglages du dictionnaire | Abrir ajustes do dicionário
词库里已有这个词条。可以点右键“重新套用词库”。 | 詞庫裡已有這個詞條。可以按右鍵「重新套用詞庫」。 | This is already in the dictionary. Right-click and choose Apply Dictionary Again. | この語句は辞書にあります。右クリックして「辞書をもう一度適用」を選んでください。 | Ya está en el diccionario. Haz clic derecho y elige «Aplicar el diccionario de nuevo». | Déjà dans le dictionnaire. Faites un clic droit et choisissez « Réappliquer le dictionnaire ». | Já está no dicionário. Clique com o botão direito e escolha “Aplicar o dicionário de novo”.
词库里已有这个词条，但没有启用。 | 詞庫裡已有這個詞條，但沒有啟用。 | This is already in the dictionary, but turned off. | この語句は辞書にありますが、オフになっています。 | Ya está en el diccionario, pero desactivado. | Déjà dans le dictionnaire, mais désactivé. | Já está no dicionário, mas desativado.
只选了一个字，容易误改。请多选一两个字。 | 只選了一個字，容易誤改。請多選一兩個字。 | One character is too short and would change other words. Select more. | 1 文字だけでは他の語も変わってしまいます。もう少し長く選んでください。 | Un solo carácter cambiaría otras palabras. Selecciona más. | Un seul caractère modifierait d’autres mots. Sélectionnez-en plus. | Um só caractere mudaria outras palavras. Selecione mais.
请只选写错的词，不要带标点。 | 請只選寫錯的詞，不要帶標點。 | Select only the wrong word, without punctuation. | 間違った語だけを、句読点を含めずに選んでください。 | Selecciona solo la palabra incorrecta, sin puntuación. | Sélectionnez seulement le mot erroné, sans ponctuation. | Selecione só a palavra errada, sem pontuação.
请只在一段正文里选词，不要跨段。 | 請只在一段正文裡選詞，不要跨段。 | Select a word inside one paragraph of the text. | 1 つの段落の本文の中で語を選んでください。 | Selecciona una palabra dentro de un solo párrafo. | Sélectionnez un mot dans un seul paragraphe. | Selecione uma palavra dentro de um só parágrafo.
这里已经被词条改过。请在设置的“词库”里改原来的词条。 | 這裡已經被詞條改過。請在設定的「詞庫」裡改原來的詞條。 | An entry has already changed this. Edit that entry in the dictionary settings. | ここはすでに辞書の項目で変更されています。設定の辞書で元の項目を編集してください。 | Una entrada ya cambió esto. Edita esa entrada en los ajustes del diccionario. | Une entrée a déjà modifié ce passage. Modifiez-la dans les réglages du dictionnaire. | Uma entrada já mudou isto. Edite essa entrada nos ajustes do dicionário.
网址、路径和长词的一部分不能替换。 | 網址、路徑和長詞的一部分不能取代。 | Web addresses, paths and parts of longer words cannot be replaced. | URL、パス、長い単語の一部は置き換えられません。 | No se pueden reemplazar direcciones web, rutas ni partes de palabras más largas. | Les adresses web, les chemins et les parties de mots plus longs ne peuvent pas être remplacés. | Endereços web, caminhos e partes de palavras maiores não podem ser trocados.
没有删掉，请再试一次。 | 沒有刪掉，請再試一次。 | It could not be deleted. Try again. | 削除できませんでした。もう一度お試しください。 | No se pudo eliminar. Inténtalo de nuevo. | Suppression impossible. Réessayez. | Não foi possível excluir. Tente de novo.
删除“%@”的文字？ | 刪除「%@」的文字？ | Delete the text of “%@”? | 「%@」の文字を削除しますか？ | ¿Eliminar el texto de «%@»? | Supprimer le texte de « %@ » ? | Excluir o texto de “%@”?
转录文字 | 轉錄文字 | Transcript text | 文字起こしの本文 | Texto de la transcripción | Texte de la transcription | Texto da transcrição
带时间 | 帶時間 | Include times | 時刻を含める | Incluir tiempos | Inclure les temps | Incluir tempos
纯文本 | 純文字 | Plain Text | プレーンテキスト | Texto sin formato | Texte brut | Texto simples
不能覆盖原来的音频，请换一个名字。 | 不能覆蓋原來的音訊，請換一個名字。 | The original audio cannot be replaced. Choose another name. | 元の音声は上書きできません。別の名前にしてください。 | No se puede reemplazar el audio original. Elige otro nombre. | L’audio d’origine ne peut pas être remplacé. Choisissez un autre nom. | O áudio original não pode ser substituído. Escolha outro nome.
没有导出，请检查磁盘空间和文件夹权限。 | 沒有匯出，請檢查磁碟空間和檔案夾權限。 | Not exported. Check the disk space and folder permissions. | 書き出せませんでした。ディスクの空き容量とフォルダの権限を確認してください。 | No se exportó. Comprueba el espacio en disco y los permisos de la carpeta. | Non exporté. Vérifiez l’espace disque et les droits du dossier. | Não foi exportado. Verifique o espaço em disco e as permissões da pasta.
还有转录的文字没有存上 | 還有轉錄的文字沒有存上 | Some transcripts are not saved | 保存されていない文字起こしがあります | Hay transcripciones sin guardar | Des transcriptions ne sont pas enregistrées | Há transcrições não salvas
返回转录 | 返回轉錄 | Back to Transcripts | 文字起こしに戻る | Volver a las transcripciones | Retour aux transcriptions | Voltar às transcrições
点图标打开 Sayfall。关掉这项后，只在窗口开着时显示图标。 | 按圖像打開 Sayfall。關掉這項後，只在視窗開著時顯示圖像。 | Click the icon to open Sayfall. When off, the icon only shows while the window is open. | アイコンをクリックすると Sayfall が開きます。オフにすると、ウインドウを開いている間だけ表示されます。 | Haz clic en el icono para abrir Sayfall. Si lo desactivas, solo se muestra con la ventana abierta. | Cliquez sur l’icône pour ouvrir Sayfall. Désactivée, elle n’apparaît que lorsque la fenêtre est ouverte. | Clique no ícone para abrir o Sayfall. Se desativar, ele só aparece com a janela aberta.
第三方模型 | 第三方模型 | Online Models | 外部モデル | Modelos en línea | Modèles en ligne | Modelos online
不使用 | 不使用 | Off | 使わない | No usar | Désactivé | Não usar
AI 总结 | AI 總結 | AI Summary | AI 要約 | Resumen de IA | Résumé IA | Resumo de IA
其他模型… | 其他模型… | Other Model… | 他のモデル… | Otro modelo… | Autre modèle… | Outro modelo…
%@ 的其他模型 | %@ 的其他模型 | Other %@ Model | %@ の他のモデル | Otro modelo de %@ | Autre modèle %@ | Outro modelo da %@
模型名称 | 模型名稱 | Model name | モデル名 | Nombre del modelo | Nom du modèle | Nome do modelo
按服务商文档里的名称填写。 | 請按服務商文件裡的名稱填寫。 | Use the name from the service’s documentation. | サービスの説明にある名前を入力してください。 | Usa el nombre que aparece en la documentación del servicio. | Utilisez le nom indiqué dans la documentation du service. | Use o nome que está na documentação do serviço.
还没有密钥 | 還沒有金鑰 | No key yet | キーは未設定です | Aún sin clave | Pas encore de clé | Ainda sem chave
测试连接… | 測試連線… | Test… | 接続テスト… | Probar… | Tester… | Testar…
正在测试… | 正在測試… | Testing… | テスト中… | Probando… | Test en cours… | Testando…
连接正常 | 連線正常 | Connected | 接続できました | Conexión correcta | Connexion réussie | Conexão funcionando
测试 | 測試 | Test | テスト | Probar | Tester | Testar
测试 %@ 的连接？ | 測試 %@ 的連線？ | Test the connection to %@? | %@ への接続をテストしますか？ | ¿Probar la conexión con %@? | Tester la connexion à %@ ? | Testar a conexão com %@?
会向 %@ 发送一句固定的话，可能收取很少的费用。不发送你的任何内容。 | 會向 %@ 傳送一句固定的話，可能收取很少的費用。不傳送你的任何內容。 | One fixed sentence is sent to %@, which may cost a tiny amount. Nothing of yours is sent. | 決まった一文を %@ に送信します。わずかな料金がかかることがあります。あなたの内容は送信しません。 | Se envía una frase fija a %@, con un posible coste mínimo. No se envía nada tuyo. | Une phrase fixe est envoyée à %@, avec un coût minime éventuel. Rien de personnel n’est envoyé. | Uma frase fixa é enviada para %@, com um possível custo mínimo. Nada seu é enviado.
移除 %@ 的密钥？ | 移除 %@ 的金鑰？ | Remove the %@ key? | %@ のキーを削除しますか？ | ¿Quitar la clave de %@? | Retirer la clé %@ ? | Remover a chave da %@?
AI 总结会改为不使用。已有的总结不会删除。 | AI 總結會改為不使用。已有的總結不會刪除。 | AI Summary is turned off. Existing summaries are kept. | AI 要約はオフになります。作成済みの要約は残ります。 | El resumen de IA se desactiva. Los resúmenes ya creados se conservan. | Le résumé IA est désactivé. Les résumés existants sont conservés. | O resumo de IA é desativado. Os resumos existentes são mantidos.
已有的总结不会删除。 | 已有的總結不會刪除。 | Existing summaries are kept. | 作成済みの要約は残ります。 | Los resúmenes ya creados se conservan. | Les résumés existants sont conservés. | Os resumos existentes são mantidos.
没有移除，请再试一次。 | 沒有移除，請再試一次。 | It could not be removed. Try again. | 削除できませんでした。もう一度お試しください。 | No se pudo quitar. Inténtalo de nuevo. | Suppression impossible. Réessayez. | Não foi possível remover. Tente de novo.
设置 %@ | 設定 %@ | Set Up %@ | %@ の設定 | Configurar %@ | Configurer %@ | Configurar %@
API 密钥 | API 金鑰 | API key | API キー | Clave de API | Clé d’API | Chave de API
粘贴密钥 | 貼上金鑰 | Paste the key | キーを貼り付け | Pega la clave | Collez la clé | Cole a chave
没有存上。请检查密钥是否完整，再试一次。 | 沒有存上。請檢查金鑰是否完整，再試一次。 | Not saved. Check that the key is complete and try again. | 保存できませんでした。キー全体が入っているか確認して、もう一度お試しください。 | No se guardó. Comprueba que la clave esté completa e inténtalo de nuevo. | Non enregistrée. Vérifiez que la clé est complète et réessayez. | Não foi salva. Confira se a chave está completa e tente de novo.
密钥存在这台 Mac 的文件里，没有加密。保存不会发送任何内容，费用由你的 %@ 账号承担。 | 金鑰存在這台 Mac 的檔案裡，沒有加密。儲存不會傳送任何內容，費用由你的 %@ 帳號承擔。 | The key is kept in a file on this Mac, not encrypted. Saving sends nothing. Your %@ account pays for use. | キーはこの Mac のファイルに暗号化せずに保存します。保存しても何も送信しません。料金は %@ アカウントに請求されます。 | La clave se guarda sin cifrar en un archivo de este Mac. Guardarla no envía nada. El uso se cobra a tu cuenta de %@. | La clé est conservée sans chiffrement dans un fichier de ce Mac. L’enregistrer n’envoie rien. L’utilisation est facturée à votre compte %@. | A chave fica em um arquivo deste Mac, sem criptografia. Salvar não envia nada. O uso é cobrado na sua conta da %@.
OpenAI 写明接口内容默认不用于训练，最多保留 30 天。 | OpenAI 寫明介面內容預設不用於訓練，最多保留 30 天。 | OpenAI says API content is not used for training by default and is kept for up to 30 days. | OpenAI は、API の内容を既定では学習に使わず、最長 30 日間保持すると説明しています。 | OpenAI indica que el contenido de la API no se usa para entrenar por defecto y se conserva hasta 30 días. | OpenAI indique que le contenu de l’API ne sert pas à l’entraînement par défaut et est conservé 30 jours au plus. | A OpenAI informa que o conteúdo da API não é usado para treino por padrão e é mantido por até 30 dias.
DeepSeek 的数据存在中国境内，没有说明接口内容是否用于训练。 | DeepSeek 的資料存在中國境內，沒有說明介面內容是否用於訓練。 | DeepSeek stores data in China and does not say whether API content is used for training. | DeepSeek はデータを中国国内に保存します。API の内容を学習に使うかどうかは明記していません。 | DeepSeek guarda los datos en China y no aclara si el contenido de la API se usa para entrenar. | DeepSeek stocke les données en Chine et ne précise pas si le contenu de l’API sert à l’entraînement. | A DeepSeek guarda os dados na China e não informa se o conteúdo da API é usado para treino.
创建密钥 | 建立金鑰 | Create a key | キーを作成 | Crear una clave | Créer une clé | Criar uma chave
怎样处理数据 | 怎樣處理資料 | How data is handled | データの扱い | Cómo se tratan los datos | Traitement des données | Como os dados são tratados
支持的地区 | 支援的地區 | Supported regions | 対応地域 | Regiones admitidas | Régions prises en charge | Regiões atendidas
读不到 %@ 的密钥，请在设置里重新填写。 | 讀不到 %@ 的金鑰，請在設定裡重新填寫。 | The %@ key could not be read. Enter it again in Settings. | %@ のキーを読み取れません。設定で入力し直してください。 | No se pudo leer la clave de %@. Vuelve a introducirla en Ajustes. | Impossible de lire la clé %@. Saisissez-la à nouveau dans les réglages. | Não foi possível ler a chave da %@. Digite-a de novo nos Ajustes.
%@ 不接受这个密钥，请检查后重新填写。 | %@ 不接受這個金鑰，請檢查後重新填寫。 | %@ did not accept the key. Check it and enter it again. | %@ がキーを受け付けませんでした。確認して入力し直してください。 | %@ no aceptó la clave. Compruébala y vuelve a introducirla. | %@ a refusé la clé. Vérifiez-la et saisissez-la à nouveau. | %@ não aceitou a chave. Confira e digite de novo.
%@ 账号余额不足，或已达到用量上限。 | %@ 帳號餘額不足，或已達到用量上限。 | Your %@ account is out of credit or has reached its limit. | %@ アカウントの残高が不足しているか、上限に達しています。 | Tu cuenta de %@ no tiene saldo o ha llegado a su límite. | Votre compte %@ n’a plus de crédit ou a atteint sa limite. | Sua conta da %@ está sem saldo ou atingiu o limite.
%@ 拒绝了请求。账号可能没有权限，或当前地区不支持。 | %@ 拒絕了請求。帳號可能沒有權限，或目前地區不支援。 | %@ refused the request. Your account may lack access, or your region is not supported. | %@ がリクエストを拒否しました。アカウントに権限がないか、お住まいの地域が対象外の可能性があります。 | %@ rechazó la solicitud. Puede que tu cuenta no tenga acceso o que tu región no esté admitida. | %@ a refusé la requête. Votre compte n’y a peut-être pas accès, ou votre région n’est pas prise en charge. | %@ recusou o pedido. Sua conta pode não ter acesso ou sua região não é atendida.
这个模型不能使用，请换一个。 | 這個模型不能使用，請換一個。 | This model is not available. Choose another one. | このモデルは使えません。別のモデルを選んでください。 | Este modelo no está disponible. Elige otro. | Ce modèle n’est pas disponible. Choisissez-en un autre. | Este modelo não está disponível. Escolha outro.
%@ 现在太忙，请稍后再试。 | %@ 現在太忙，請稍後再試。 | %@ is busy. Try again later. | %@ が混み合っています。しばらくしてからお試しください。 | %@ está saturado. Inténtalo más tarde. | %@ est surchargé. Réessayez plus tard. | %@ está sobrecarregado. Tente mais tarde.
文字太长，这个模型一次放不下。 | 文字太長，這個模型一次放不下。 | The text is too long for this model. | 文章が長すぎて、このモデルでは一度に扱えません。 | El texto es demasiado largo para este modelo. | Le texte est trop long pour ce modèle. | O texto é longo demais para este modelo.
%@ 没有处理这份内容。 | %@ 沒有處理這份內容。 | %@ declined to process this content. | %@ はこの内容を処理しませんでした。 | %@ no procesó este contenido. | %@ n’a pas traité ce contenu. | %@ não processou este conteúdo.
%@ 不接受这个请求。 | %@ 不接受這個請求。 | %@ did not accept the request. | %@ がリクエストを受け付けませんでした。 | %@ no aceptó la solicitud. | %@ n’a pas accepté la requête. | %@ não aceitou o pedido.
连不上 %@，没有发送。请检查网络。 | 連不上 %@，沒有傳送。請檢查網路。 | Could not reach %@. Nothing was sent. Check your connection. | %@ に接続できません。何も送信していません。ネットワークを確認してください。 | No se pudo conectar con %@. No se envió nada. Revisa la conexión. | Impossible de joindre %@. Rien n’a été envoyé. Vérifiez la connexion. | Não foi possível conectar a %@. Nada foi enviado. Verifique a conexão.
没有收到回复。文字可能已发送，也可能已收费。 | 沒有收到回覆。文字可能已傳送，也可能已收費。 | No reply arrived. The text may have been sent and may have been charged. | 返信がありませんでした。文章は送信され、料金が発生した可能性があります。 | No llegó respuesta. Puede que el texto se haya enviado y cobrado. | Aucune réponse. Le texte a peut-être été envoyé et facturé. | Não houve resposta. O texto pode ter sido enviado e cobrado.
回复不完整，没有采用。可能已收费。 | 回覆不完整，沒有採用。可能已收費。 | The reply was incomplete and was not used. It may have been charged. | 返信が不完全なため使いませんでした。料金が発生した可能性があります。 | La respuesta llegó incompleta y no se usó. Puede que se haya cobrado. | La réponse était incomplète et n’a pas été utilisée. Elle a peut-être été facturée. | A resposta veio incompleta e não foi usada. Pode ter sido cobrada.
回复里的出处对不上原文，没有采用。可能已收费。 | 回覆裡的出處對不上原文，沒有採用。可能已收費。 | The sources in the reply do not match the text, so it was not used. It may have been charged. | 返信の出典が原文と一致しないため使いませんでした。料金が発生した可能性があります。 | Las referencias de la respuesta no coinciden con el texto y no se usó. Puede que se haya cobrado. | Les références de la réponse ne correspondent pas au texte ; elle n’a pas été utilisée. Elle a peut-être été facturée. | As referências da resposta não batem com o texto, e ela não foi usada. Pode ter sido cobrada.
生成时原文有变化，这次的结果没有采用。 | 產生時原文有變化，這次的結果沒有採用。 | The text changed in the meantime, so this result was not used. | 作成中に原文が変わったため、この結果は使いませんでした。 | El texto cambió mientras tanto y este resultado no se usó. | Le texte a changé entre-temps ; ce résultat n’a pas été utilisé. | O texto mudou nesse meio-tempo, e este resultado não foi usado.
复制原文 | 拷貝原文 | Copy Transcript | 原文をコピー | Copiar transcripción | Copier la transcription | Copiar transcrição
复制总结 | 拷貝總結 | Copy Summary | 要約をコピー | Copiar resumen | Copier le résumé | Copiar resumo
更多 | 更多 | More | その他 | Más | Plus | Mais
导出总结… | 匯出總結… | Export Summary… | 要約を書き出す… | Exportar resumen… | Exporter le résumé… | Exportar resumo…
重新生成… | 重新產生… | Summarize Again… | 作り直す… | Resumir de nuevo… | Refaire le résumé… | Resumir de novo…
删除总结… | 刪除總結… | Delete Summary… | 要約を削除… | Eliminar resumen… | Supprimer le résumé… | Excluir resumo…
删除这份总结？ | 刪除這份總結？ | Delete this summary? | この要約を削除しますか？ | ¿Eliminar este resumen? | Supprimer ce résumé ? | Excluir este resumo?
转录的文字不受影响。 | 轉錄的文字不受影響。 | The transcript is not affected. | 文字起こしの本文には影響しません。 | La transcripción no se ve afectada. | La transcription n’est pas touchée. | A transcrição não é afetada.
%@ 总结 | %@ 總結 | %@ Summary | %@ 要約 | %@ Resumen | %@ Résumé | %@ Resumo
删除后不能恢复，AI 总结也会一起删除。原来的音频和已导出的文件不受影响。 | 刪除後無法復原，AI 總結也會一起刪除。原來的音訊和已匯出的檔案不受影響。 | This cannot be undone. The AI summary is deleted too. The audio and exported files are not affected. | 元に戻せません。AI 要約も一緒に削除されます。元の音声と書き出したファイルには影響しません。 | No se puede deshacer. También se elimina el resumen de IA. El audio y los archivos exportados no se ven afectados. | Cette action est irréversible. Le résumé IA est aussi supprimé. L’audio et les fichiers exportés ne sont pas touchés. | Não dá para desfazer. O resumo de IA também é excluído. O áudio e os arquivos exportados não são afetados.
总结要用第三方模型，先填一个密钥。 | 總結要用第三方模型，先填一個金鑰。 | Summaries use an online model. Add a key first. | 要約には外部モデルを使います。先にキーを設定してください。 | Los resúmenes usan un modelo en línea. Añade antes una clave. | Les résumés utilisent un modèle en ligne. Ajoutez d’abord une clé. | Os resumos usam um modelo online. Adicione uma chave antes.
先在设置里选择总结用的模型。 | 先在設定裡選擇總結用的模型。 | Choose a model for summaries in Settings first. | 先に設定で要約に使うモデルを選んでください。 | Elige antes en Ajustes un modelo para los resúmenes. | Choisissez d’abord un modèle pour les résumés dans les réglages. | Escolha antes um modelo para resumos nos Ajustes.
转录完成并保存后才能总结。 | 轉錄完成並儲存後才能總結。 | Available once the transcript is finished and saved. | 文字起こしが完了して保存されると要約できます。 | Disponible cuando la transcripción esté terminada y guardada. | Disponible une fois la transcription terminée et enregistrée. | Disponível quando a transcrição terminar e for salva.
没有可以总结的文字。 | 沒有可以總結的文字。 | There is no text to summarize. | 要約できる文章がありません。 | No hay texto que resumir. | Il n’y a pas de texte à résumer. | Não há texto para resumir.
文字太长，一次放不下，不能总结。 | 文字太長，一次放不下，不能總結。 | The text is too long to summarize at once. | 文章が長すぎるため、一度に要約できません。 | El texto es demasiado largo para resumirlo de una vez. | Le texte est trop long pour être résumé en une fois. | O texto é longo demais para resumir de uma vez.
另一份正在生成，完成后才能开始。 | 另一份正在產生，完成後才能開始。 | Another summary is being written. Wait until it is done. | 別の要約を作成中です。完了するまでお待ちください。 | Se está creando otro resumen. Espera a que termine. | Un autre résumé est en cours. Attendez qu’il soit terminé. | Outro resumo está sendo criado. Aguarde até terminar.
缺 %@ 段，没有包括在总结里： | 缺 %@ 段，沒有包括在總結裡： | Missing parts, not in this summary (%@): | 要約に含まれていない部分（%@）： | Partes que faltan en este resumen (%@): | Parties absentes de ce résumé (%@) : | Partes que faltam neste resumo (%@):
录音里可能有别人的话，请先确认可以分享。 | 錄音裡可能有別人的話，請先確認可以分享。 | The recording may include other people. Make sure you may share what they said. | 録音にはほかの人の発言が含まれることがあります。共有してよいか確認してください。 | La grabación puede incluir a otras personas. Asegúrate de poder compartir lo que dijeron. | L’enregistrement peut contenir les propos d’autres personnes. Vérifiez que vous pouvez les partager. | A gravação pode ter falas de outras pessoas. Confirme que você pode compartilhá-las.
目前总结只用简体中文写。 | 目前總結只用簡體中文寫。 | For now, summaries are written in Simplified Chinese only. | 現在、要約は簡体字中国語のみです。 | Por ahora, los resúmenes solo se escriben en chino simplificado. | Pour l’instant, les résumés sont rédigés uniquement en chinois simplifié. | Por enquanto, os resumos são escritos apenas em chinês simplificado.
由 %@ 生成，可能有错，请核对原文 | 由 %@ 產生，可能有錯，請核對原文 | Written by %@. It may contain mistakes, so check the transcript | %@ が作成しました。誤りがあるかもしれないので原文を確認してください | Escrito por %@. Puede contener errores: compáralo con la transcripción | Rédigé par %@. Des erreurs sont possibles : vérifiez la transcription | Escrito por %@. Pode conter erros, confira a transcrição
原文后来改过，这份总结可能过时。 | 原文後來改過，這份總結可能過時。 | The transcript has changed since. This summary may be outdated. | 原文がその後変わりました。この要約は古い可能性があります。 | La transcripción ha cambiado desde entonces. Este resumen puede estar desactualizado. | La transcription a changé depuis. Ce résumé est peut-être dépassé. | A transcrição mudou depois. Este resumo pode estar desatualizado.
总结没有存上，请检查磁盘空间。 | 總結沒有存上，請檢查磁碟空間。 | The summary was not saved. Check the disk space. | 要約を保存できませんでした。ディスクの空き容量を確認してください。 | El resumen no se guardó. Comprueba el espacio en disco. | Le résumé n’a pas été enregistré. Vérifiez l’espace disque. | O resumo não foi salvo. Verifique o espaço em disco.
正在保存… | 正在儲存… | Saving… | 保存中… | Guardando… | Enregistrement… | Salvando…
重新保存 | 重新儲存 | Save Again | もう一度保存 | Guardar de nuevo | Réenregistrer | Salvar de novo
返回 | 返回 | Back | 戻る | Volver | Retour | Voltar
概述 | 概述 | Overview | 概要 | Resumen general | Aperçu | Visão geral
要点 | 要點 | Key Points | 要点 | Puntos clave | Points clés | Pontos principais
决定 | 決定 | Decisions | 決定事項 | Decisiones | Décisions | Decisões
待办 | 待辦 | To Do | やること | Pendientes | À faire | A fazer
未定 | 未定 | Undecided | 未定 | Sin decidir | En suspens | Em aberto
转录原文 | 原文 | Transcript | 原文 | Transcripción | Transcription | Transcrição
在这台 Mac 上转录，音频不上传，也不改动原文件。文字会留在列表里，直到你删除。不复制音频，只记住它的位置。系统备份里可能还有已删除的文字。 | 在這台 Mac 上轉錄，音訊不上傳，也不改動原檔案。文字會留在列表裡，直到你刪除。不拷貝音訊，只記住它的位置。系統備份裡可能還有已刪除的文字。 | Transcribed on this Mac. The audio is not uploaded and your file is not changed. The text stays in the list until you delete it. The audio is not copied, only its location is remembered. System backups may still hold deleted text. | この Mac で文字起こしします。音声はアップロードせず、元のファイルも変更しません。文字は削除するまでリストに残ります。音声はコピーせず、場所だけを記録します。システムのバックアップには削除した文字が残っていることがあります。 | Se transcribe en este Mac. El audio no se sube y tu archivo no cambia. El texto queda en la lista hasta que lo elimines. El audio no se copia, solo se recuerda dónde está. Las copias de seguridad del sistema pueden conservar texto eliminado. | La transcription se fait sur ce Mac. L’audio n’est pas envoyé et votre fichier n’est pas modifié. Le texte reste dans la liste jusqu’à sa suppression. L’audio n’est pas copié, seul son emplacement est retenu. Les sauvegardes du système peuvent encore contenir du texte supprimé. | A transcrição é feita neste Mac. O áudio não é enviado e o seu arquivo não muda. O texto fica na lista até você excluir. O áudio não é copiado, só o local dele é lembrado. Backups do sistema ainda podem ter texto excluído.
转录与总结 | 轉錄與總結 | Files & Summaries | 文字起こしと要約 | Archivos y resumen | Fichiers et résumés | Arquivos e resumos
音频转录 | 音訊轉錄 | Audio Transcription | 音声の文字起こし | Transcripción de audio | Transcription audio | Transcrição de áudio
总结模型 | 總結模型 | Model | 要約モデル | Modelo | Modèle | Modelo
润色模型 | 潤飾模型 | Polishing model | 校正モデル | Modelo para pulir | Modèle de retouche | Modelo de refinamento
本机模型 | 本機模型 | On This Mac | この Mac のモデル | En este Mac | Sur ce Mac | Neste Mac
语音识别 | 語音辨識 | Speech recognition | 音声認識 | Reconocimiento de voz | Reconnaissance vocale | Reconhecimento de voz
文字润色 | 文字潤飾 | Text polishing | 文章の校正 | Pulido de texto | Retouche de texte | Refinamento de texto
没有使用 | 未使用 | Not in use | 未使用 | Sin usar | Non utilisé | Sem uso
润色在用 | 潤飾使用中 | Used for polishing | 校正で使用中 | En uso: pulido | Utilisé pour la retouche | Em uso: refinamento
密钥已保存 | 金鑰已儲存 | Key saved | キー保存済み | Clave guardada | Clé enregistrée | Chave salva
更换密钥… | 更換金鑰… | Change Key… | キーを変更… | Cambiar clave… | Changer la clé… | Trocar chave…
移除密钥… | 移除金鑰… | Remove Key… | キーを削除… | Eliminar clave… | Supprimer la clé… | Remover chave…
更换模型… | 更換模型… | Change Model… | モデルを変更… | Cambiar modelo… | Changer de modèle… | Trocar modelo…
添加并用于听写 | 加入並用於聽寫 | Add and Use for Dictation | 追加して音声入力で使う | Añadir y usar para dictar | Ajouter et utiliser pour la dictée | Adicionar e usar no ditado
生成总结 | 產生總結 | Create Summary | 要約を作成 | Crear resumen | Créer le résumé | Criar resumo
总结将由 %@ 生成 | 總結將由 %@ 產生 | %@ will write the summary | 要約は %@ が作成します | %@ escribirá el resumen | %@ rédigera le résumé | %@ vai escrever o resumo
原文有 %@ 段转录失败，总结里不会有这些内容。 | 原文有 %@ 段轉錄失敗，總結裡不會有這些內容。 | Not transcribed, so not in the summary: %@ | 原文に文字起こしできなかった箇所が %@ か所あります。要約には含まれません。 | Partes sin transcribir que no estarán en el resumen: %@ | Passages non transcrits, absents du résumé : %@ | Trechos não transcritos que ficarão fora do resumo: %@
原文有 %@ 段转录失败，没有包括在总结里： | 原文有 %@ 段轉錄失敗，沒有包括在總結裡： | Not transcribed, so not in the summary (%@): | 文字起こしできず、要約に含まれていない箇所が %@ か所あります： | Partes sin transcribir que no están en el resumen (%@): | Passages non transcrits, absents du résumé (%@) : | Trechos não transcritos, fora do resumo (%@):
去重试 | 去重試 | Try Again | 再試行へ | Reintentar | Réessayer | Tentar de novo
%@ 正在总结中，请等待 | %@ 正在總結中，請等待 | %@ is writing the summary. Please wait | %@ が要約しています。お待ちください | %@ está escribiendo el resumen. Espera | %@ rédige le résumé. Veuillez patienter | %@ está escrevendo o resumo. Aguarde
确认取消？ | 確認取消？ | Cancel the summary? | 要約をキャンセルしますか？ | ¿Cancelar el resumen? | Annuler le résumé ? | Cancelar o resumo?
内容已经发送给 %@，取消后仍旧会产生费用。 | 內容已經傳送給 %@，取消後仍舊會產生費用。 | The text has been sent to %@. You will still be charged if you cancel. | 内容は %@ に送信済みです。キャンセルしても料金がかかります。 | El texto ya se envió a %@. Aunque canceles, se cobrará. | Le texte a déjà été envoyé à %@. Il sera facturé même si vous annulez. | O texto já foi enviado para %@. Mesmo cancelando, haverá cobrança.
取消总结 | 取消總結 | Cancel Summary | 要約をキャンセル | Cancelar resumen | Annuler le résumé | Cancelar resumo
继续等待 | 繼續等待 | Keep Waiting | 待つ | Seguir esperando | Continuer à attendre | Continuar aguardando
"""
}

/// Interface text in the current language. Untranslated text stays Chinese; Tests/main.swift reports it.
func L(_ key: String, _ arguments: CVarArg...) -> String {
    let language = L10n.current
    let index = AppLanguage.available.firstIndex(of: language) ?? 0
    let text = L10n.table[key]?[index] ?? key
    return arguments.isEmpty ? text : String(format: text, locale: Locale(identifier: language.rawValue), arguments: arguments)
}

import SwiftUI

struct Preferences: View {
    @EnvironmentObject var m:LiveModel
    private func example(_ language:Tongue) -> String {
        switch language {
        case .zh: "下一场会议两点开始。"
        case .en: "The next meeting starts at two."
        case .de: "Die nächste Besprechung beginnt um zwei Uhr."
        case .fr: "La prochaine réunion commence à deux heures."
        case .ja: "次の会議は2時に始まります。"
        case .es: "La próxima reunión empieza a las dos."
        case .it: "La prossima riunione inizia alle due."
        case .ko: "다음 회의는 두 시에 시작합니다."
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:21) {
                PageTitle(m.t("设置"))
                section("通用") {
                    HStack {
                        Label(m.t("界面语言"),systemImage:"globe")
                        Spacer()
                        Picker(m.t("界面语言"),selection:$m.ui) {
                            ForEach(Tongue.interfaces) { l in Text(l.native).tag(l) }
                        }.labelsHidden().frame(width:190)
                    }
                    Divider()
                    HStack {
                        Label(m.account ?? m.t("访客"),systemImage:m.account == nil ? "person":"lock.fill")
                        Spacer()
                        Button(m.t(m.account == nil ? "登录本机账号":"退出登录")) {
                            if m.account == nil {m.showAccount = true} else {m.changeAccount(nil)}
                        }
                    }
                }
                section("悬浮字幕") {
                    VStack(spacing:7) {
                        if m.mode != .translated || !m.isTwoWay {
                            Text(example(m.from)).font(.system(size:m.mode == .bilingual && m.isTwoWay ? m.fontSize * 0.78 : m.fontSize))
                                .foregroundStyle(.white.opacity(0.94))
                        }
                        if m.mode != .original && m.isTwoWay {
                            Text(example(m.to)).font(.system(size:m.fontSize,weight:.semibold)).foregroundStyle(.white)
                        }
                    }.multilineTextAlignment(.center).padding(15)
                        .frame(maxWidth:.infinity,minHeight:104)
                        .background(Color(red:0.09,green:0.09,blue:0.17).opacity(m.opacity),in:RoundedRectangle(cornerRadius:12))
                        .accessibilityLabel(m.t("字幕预览"))
                    Picker(m.t("字幕显示"),selection:$m.mode) {
                        ForEach(CaptionMode.allCases) {mode in Text(m.t(mode.label)).tag(mode)}
                    }.pickerStyle(.segmented).disabled(!m.isTwoWay)
                    HStack {
                        Slider(value:$m.fontSize,in:16...32,step:2) {Text(m.t("字号")).frame(minWidth:75,alignment:.leading)}
                        Text("\(Int(m.fontSize)) pt").monospacedDigit().frame(width:55)
                    }
                    HStack {
                        Slider(value:$m.opacity,in:0.45...1,step:0.05) {Text(m.t("背景")).frame(minWidth:75,alignment:.leading)}
                        Text("\(Int((m.opacity*100).rounded()))%").monospacedDigit().frame(width:55)
                    }
                    Text(m.t("锁定后无法拖动悬浮窗。隐藏工具栏后，点击字幕即可恢复。")).font(.callout).foregroundStyle(.secondary)
                }
                section("记录与隐私") {
                    Toggle(m.t("自动保存同传记录"),isOn:$m.keep).toggleStyle(.switch)
                    Text(m.t(m.account == nil ? "访客记录以明文保存在此 Mac。登录本机账号后，新记录将加密保存。":"新记录使用本机账号加密保存。导出的文件为明文，请妥善保管。"))
                        .foregroundStyle(.secondary)
                    Divider()
                    Text(m.t("翻译电脑声音需允许屏幕与系统录音，应用仅处理声音。翻译现场声音需允许麦克风。")).foregroundStyle(.secondary)
                    HStack {
                        Button(m.t("麦克风权限")) {open("Microphone")}
                        Button(m.t("屏幕与系统录音")) {open("ScreenCapture")}
                    }
                }
                let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "2.0.0"
                Text("LingoWave   ·   " + version).font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal,34).padding(.vertical,28)
        }
    }
    func section<Content:View>(_ title:String,@ViewBuilder content:()->Content)->some View {
        VStack(alignment:.leading,spacing:10) {
            Text(m.t(title)).font(.headline)
            VStack(alignment:.leading,spacing:14,content:content).frame(maxWidth:.infinity,alignment:.leading)
                .padding(18).surface(14)
        }
    }
    func open(_ page:String) {
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_" + page) {
            NSWorkspace.shared.open(url)
        }
    }
}

struct AccountForm:View {
    @EnvironmentObject var m:LiveModel
    @State private var registering = false
    @State private var identifier = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var busy = false
    @State private var errorMessage = ""
    var body:some View {
        VStack(alignment:.leading,spacing:17) {
            HStack {
                Label(m.t("本机账号"),systemImage:"lock.shield").font(.title2.bold())
                Spacer()
                CloseButton(title:m.t("关闭")) {m.showAccount = false}
            }
            Text(m.t("账号仅用于加密保存在这台 Mac 上的记录。")).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Picker("",selection:$registering) {
                Text(m.t("登录")).tag(false)
                Text(m.t("注册")).tag(true)
            }.pickerStyle(.segmented).labelsHidden().onChange(of:registering){_,_ in password = ""; confirmation = ""; errorMessage = ""}
            TextField(m.t("邮箱或中国大陆手机号"),text:$identifier).textContentType(.username)
            SecureField(m.t("密码（至少 8 位）"),text:$password).textContentType(registering ? .newPassword:.password)
            if registering {
                SecureField(m.t("再次输入密码"),text:$confirmation)
                Text(m.t("请牢记密码，忘记后无法恢复加密记录。")).font(.callout).foregroundStyle(.secondary)
            }
            if !errorMessage.isEmpty {Text(errorMessage).foregroundStyle(.red).fixedSize(horizontal:false,vertical:true)}
            Button(action:submit) {
                HStack {
                    if busy {ProgressView().controlSize(.small)}
                    Text(m.t(registering ? "注册并登录":"登录"))
                }
            }.keyboardShortcut(.defaultAction).buttonStyle(AccentButton(big:true)).disabled(identifier.isEmpty || password.isEmpty || (registering && confirmation.isEmpty))
        }.controlSize(.large).padding(28).frame(width:428)
            .disabled(busy).interactiveDismissDisabled(busy).tint(.brand)
    }
    private func submit() {
        guard !busy else {return}
        if registering && password != confirmation {errorMessage = m.t("两次输入的密码不一致。");return}
        busy = true
        let login = identifier, secret = password, create = registering
        Task {
            defer {busy = false}
            do {
                let vault = try await Task.detached(priority:.userInitiated) {
                    try create ? LocalVault.register(account:login,password:secret):LocalVault.login(account:login,password:secret)
                }.value
                password = ""
                confirmation = ""
                m.changeAccount(vault)
            } catch { errorMessage = m.t(error.localizedDescription) }
        }
    }
}

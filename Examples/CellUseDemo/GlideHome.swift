import AVFAudio
import Combine
import NetworkExtension
import SwiftUI
import UserNotifications
import SafariServices
import UniformTypeIdentifiers

private struct ReplyVolumeWarning: View {
    @Environment(\.scenePhase) private var phase
    @State private var muted = AVAudioSession.sharedInstance().outputVolume == 0

    var body: some View {
        VStack {
            if muted {
                Label("ارفع الصوت لسماع الردود.", systemImage: "speaker.slash.fill")
                    .font(.footnote)
                    .accessibilityIdentifier("spokenRepliesMuted")
                    .padding(.bottom, 8)
            }
        }
        .onReceive(AVAudioSession.sharedInstance().publisher(for: \.outputVolume)
            .map { $0 == 0 }.removeDuplicates().receive(on: DispatchQueue.main)) { muted = $0 }
        .onChange(of: phase) { _, next in
            if next == .active { muted = AVAudioSession.sharedInstance().outputVolume == 0 }
        }
    }
}

private struct ApprovalPage: Identifiable {
    let url: URL
    let id = UUID()
}

private struct ApprovalBrowser: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url:url)
    }
    func updateUIViewController(_ controller:SFSafariViewController,context:Context) {}
}

private struct PresentedReply: Identifiable {
    let id = UUID()
    let text: String
}

struct GlideHome: View {
    @State private var vpnChoice = VPNChoice(.session)
    @State private var model = ProbeModel()
    @State private var account = GlideAccount()
    @State private var live = GlideLive()
    @State private var sharingGuide = false
    @State private var continueFromGuide = false
    @AppStorage("glide.sawSharingGuide") private var sawGuide = false
    @AppStorage("glide.connectedOnce") private var returning = false
    @State private var reconnect: Task<Void,Never>?
    @State private var cellularStep: CellularStartup?
    @State private var cellularMessage = ""
    @AppStorage(PhoneSetupRecovery.key) private var recovery = PhoneSetupRecovery.none
    private var hasPhone: Bool { returning || model.phoneReady }
    private var canStart: Bool { recovery == .none && hasPhone }
    private var resumingSetup: Bool {
        recovery != .none && account.signedIn && !account.busy && !account.checkingAccess &&
        !needsInitialCheck && !account.skydiveAccessDenied && !account.needsAccessDecision &&
        !live.active && reconnect == nil && cellularStep == nil && !showVPNWarning
    }
    @State private var showAccessConfirmation = false
    @State private var login: Task<Void,Never>?
    @State private var settings = false
    @State private var chessShortcut = false
    @State private var controlShortcut = false
    @Environment(\.colorScheme) private var colorScheme
    @State private var showSignInDetails = false
    @State private var showNotifications = false
    @State private var returnedFromSession = false
    @AppStorage(SessionNotifications.preference) private var alwaysNotify = true
    @State private var setup = false
    @State private var localTest = false
    @State private var restoreFailed = false
    @State private var finishingSetup = false
    private var choosingLogin: Bool { !account.signedIn && !account.busy }
    private var connectedBeforeSetup: Bool {
        account.signedIn && !hasPhone && recovery == .none && account.availability == .available && !account.checkingAccess &&
        !account.skydiveAccessDenied && !account.needsAccessDecision && !live.active && reconnect == nil
    }
    @State private var confirmAccountSwitch = false
    @State private var page: ApprovalPage?
    @State private var copied = false
    @AppStorage("skydive.shareConsent.v2") private var shortcutConsent = false
    @State private var share = false
    @State private var explainNotifications = false
    @State private var resumeAfterNotifications = false
    @State private var problem = ""
    @State private var expandedReply: PresentedReply?
    @State private var inbox = ReplyInbox.shared
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric private var orbSize = 164.0
    private var ink: Color { colorScheme == .dark ? Color(red:0.93,green:0.95,blue:0.98) : Color(red:0.09,green:0.14,blue:0.23) }
    private var blue: Color { colorScheme == .dark ? Color(red:0.35,green:0.65,blue:0.98) : Color(red:0.12,green:0.34,blue:0.70) }
    private var proBackground: Color { colorScheme == .dark ? Color(red:0.045,green:0.075,blue:0.13) : Color(red:0.94,green:0.95,blue:0.97) }
    private var proAccent: Color { Color(red:0.78,green:0.61,blue:0.30) }
    private func toolCard(_ title: String, detail: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                Image(systemName: icon).font(.title2.weight(.semibold)).foregroundStyle(proAccent)
                Text(title).font(.subheadline.weight(.bold)).foregroundStyle(ink)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(14)
            .background(.regularMaterial,in:RoundedRectangle(cornerRadius:18))
            .overlay { RoundedRectangle(cornerRadius:18).strokeBorder(proAccent.opacity(0.23),lineWidth:1) }
        }.buttonStyle(.plain)
    }
    private var localRouteConnected: Bool { model.localConnection.status == .connected }
    private var proDashboard: some View {
        VStack(spacing:10) {
            HStack(spacing:8) {
                Circle().fill(localRouteConnected ? Color.green : Color.orange).frame(width:8,height:8)
                Text(localRouteConnected ? "اتصال محلي فعّال" : "VPN المحلي غير متصل").font(.caption.weight(.semibold))
                Spacer()
                Image(systemName:"shield.checkered").foregroundStyle(proAccent)
            }
            .padding(12).background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
            HStack(alignment:.top,spacing:10) {
                toolCard("الشطرنج", detail:"تدريب Stockfish دون إنترنت", icon:"checkerboard.rectangle") { chessShortcut = true }
                toolCard("التحكم الذكي", detail:"أوامر الشاشة واللمس", icon:"iphone.gen3.radiowaves.left.and.right") {
                    if model.canArmControlDemo && !account.skydiveAccessDenied && !account.needsAccessDecision && !needsInitialCheck { controlShortcut = true }
                    else { settings = true }
                }
            }
        }.frame(maxWidth:380)
    }
    private var needsInitialCheck: Bool {
        account.needsInitialCheck(returning:returning)
    }

    private func checkAccess(_ source: SkyPhoneAnalytics.AccessSource) async {
        let after403 = account.requiresAccessRecheck
        if let result = await account.checkAccess() {
            if source == .retry { live.clearSessionMessage() }
            SkyPhoneAnalytics.accessChecked(result,source:source,failure:account.accessFailure,after403:after403)
        }
    }

    private func recheckDeniedAccess() async {
        guard let result = await account.recheckDeniedAccess() else { return }
        live.clearSessionMessage()
        SkyPhoneAnalytics.denialRechecked(result,failure:account.accessFailure)
    }

    private var showVPNWarning: Bool {
        model.chatGPTUnreachable && !account.needsAccessDecision && !account.skydiveAccessDenied &&
        !account.checkingAccess && !needsInitialCheck &&
        !live.active && !account.busy && reconnect == nil && hasPhone && problem.isEmpty
    }

    // A normal Stop or hangup clears the session message. Keep access and
    // VPN recovery focused on their own actions, even after an earlier failure.
    private var offerSessionTest: Bool {
        guard hasPhone, account.signedIn, !account.busy, !account.checkingAccess,
              !needsInitialCheck, !account.skydiveAccessDenied, !account.needsAccessDecision,
              !account.requiresAccessRecheck, !showVPNWarning, cellularStep == nil,
              !live.active, reconnect == nil, !setup else { return false }
        if recovery != .none { return recovery == .verification }
        return problem.isEmpty ? !live.message.isEmpty : restoreFailed
    }

    private var accessConfirmation: some View {
        Label("تم تأكيد صلاحية Skydive",systemImage:"checkmark.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color(red:0.02,green:0.43,blue:0.24))
            .fixedSize(horizontal:false,vertical:true)
    }

    private var skipArrival: Bool {
        account.checkingAccess || account.availability != nil ||
        reduceMotion || textSize.isAccessibilitySize || showsReply || live.active ||
        reconnect != nil || settings || setup || share || SkydiveLaunch.shared.pending != nil
    }

    private var title: String {
        if reconnect != nil { return "جارٍ التجهيز…" }
        if live.connected {
            if let issue = live.issue { return issue.title }
            if live.paused { return "متوقف مؤقتاً" }
            if live.speech.playing { return "جارٍ التحدث" }
            if live.quietInput { return "لم يتم رصد صوت" }
            if let note = live.note {
                switch note.kind {
                case .reply: return "الرد"
                case .done: return "تم"
                case .help: return "يحتاج إلى مساعدتك"
                case .progress: return "جارٍ التنفيذ"
                }
            }
            return live.audioReady ? "أستمع إليك" : "جارٍ الاتصال…"
        }
        if live.active { return "جارٍ الاتصال…" }
        if account.busy { return account.code.isEmpty ? "جارٍ الاتصال…" : "الموافقة في OpenAI" }
        if showVPNWarning { return "تحقق من اتصالك" }
        if !account.signedIn { return "ربط ChatGPT" }
        if account.checkingAccess || needsInitialCheck { return "جارٍ التحقق من صلاحية Skydive…" }
        if resumingSetup { return "أكمل إعداد الهاتف" }
        if connectedBeforeSetup { return "تم ربط ChatGPT" }
        if account.skydiveAccessDenied { return "تم رفض الجلسة" }
        if account.availability == .unavailable { return "Skydive غير متاح" }
        if account.needsAccessDecision { return "تعذّر التحقق من الصلاحية" }
        return canStart ? "جاهز للتحكم الذكي؟" : "ربط هذا الآيفون"
    }
    private var subtitle: String {
        if reconnect != nil { return "أبقِ الآيفون بالوضع العمودي أثناء الاتصال." }
        if showVPNWarning { return model.vpnRecoveryHint }
        if resumingSetup { return recovery.guidance }
        if let issue = live.issue { return issue.hint }
        if live.active { return live.quietInput || live.paused ? live.message : live.note?.text ?? live.message }
        if account.busy {
            if account.code.isEmpty { return "أكمل تسجيل الدخول إلى OpenAI." }
            return copied ? "ألصق الرمز في صفحة OpenAI ووافق، ثم اضغط تم للعودة." : "انسخ الرمز وافتح OpenAI بضغطة واحدة."
        }
        if !account.signedIn {
            return canStart ? "اختر الحساب الذي تريد استخدامه مع SkyPhone." : "سجّل الدخول للتحقق من صلاحية Skydive."
        }
        if connectedBeforeSetup { return "أعدّ التحكم بالهاتف لاستخدام الأوامر الصوتية." }
        if account.checkingAccess || needsInitialCheck { return "الشاشة والميكروفون متوقفان." }
        if account.skydiveAccessDenied {
            switch account.denialCheck {
            case .unavailable: return "Skydive isn’t available for this account right now. Switch accounts or check again later."
            case .unknown: return account.accessFailure?.hint ?? "Couldn’t verify Skydive access. Check your connection and try again."
            case .saveFailed: return "Couldn’t save the access check. Unlock your iPhone and try again."
            default: return "ChatGPT declined this session (HTTP 403). Check Skydive access again or switch accounts."
            }
        }
        if account.availability == .unavailable {
            return "Skydive isn’t available for this ChatGPT account right now. Switch accounts or check again later."
        }
        if account.needsAccessDecision, let failure = account.accessFailure { return failure.hint }
        if account.requiresAccessRecheck {
            return "ChatGPT refused the session (HTTP 403). Try a network where ChatGPT works, then check access again."
        }
        if account.needsAccessDecision {
            return "Check your connection and try again. If you continue, SkyPhone will verify access when you start a session."
        }
        return canStart ? "يمكن لـChatGPT سماعك ورؤية شاشتك أثناء الجلسة." : "أعدّ مشاركة الشاشة والتحكم باللمس."
    }
    private var showsReply: Bool {
        live.active && live.note != nil && live.issue == nil && !live.quietInput && !live.paused
    }

    private var actionTitle: String {
        if reconnect != nil { return "إلغاء" }
        if account.busy { return "إلغاء تسجيل الدخول" }
        if !account.signedIn { return "المتابعة باستخدام ChatGPT" }
        if account.checkingAccess || needsInitialCheck { return "جارٍ التحقق من الوصول…" }
        if account.skydiveAccessDenied { return "إعادة التحقق من الصلاحية" }
        if account.availability == .unavailable { return "تبديل حساب ChatGPT" }
        if account.needsAccessDecision { return "إعادة التحقق" }
        if recovery != .none { return "متابعة الإعداد" }
        return canStart ? "بدء المشاركة" : "إعداد التحكم بالهاتف"
    }

    private func handleShortcut() {
        guard phase == .active, SkydiveLaunch.shared.consume() else { return }
        guard cellularStep == nil, !live.active, reconnect == nil, !account.busy, !setup, !localTest,
              !share, !explainNotifications, !resumeAfterNotifications, !inbox.presented, page == nil else { return }
        account.restoreIfNeeded()
        guard !account.skydiveAccessDenied, !account.needsAccessDecision, !needsInitialCheck else { return }
        if settings {
            settings = false
            problem = canStart ? "Settings closed. Tap Start sharing when you’re ready." : ""
            return
        }
        beginSharing(fromShortcut:true)
    }

    private func startLogin(usingCode: Bool) {
        guard choosingLogin, login == nil else { return }
        SkyPhoneAnalytics.gate(.signInPrompt)
        problem = ""
        login = Task { @MainActor in
            defer { login = nil }
            copied = false
            SkyPhoneAnalytics.gate(.login, codeLogin:usingCode)
            do {
                if usingCode { try await account.login() }
                else { try await account.browserLogin(browser: SharedBrowser.current()) }
                SkyPhoneAnalytics.gate(.signedIn, codeLogin:usingCode)
                await checkAccess(usingCode ? .code : .browser)
            } catch {
                let cancelled = Task.isCancelled || error is CancellationError
                SkyPhoneAnalytics.gate(.blocked, reason:cancelled ? .signInCancelled : .signInFailed, codeLogin:usingCode)
                if !cancelled { problem = error.localizedDescription }
            }
        }
    }

    private func beginSharing(fromShortcut: Bool) {
        // Check access on the current network before starting phone or VPN setup.
        if !account.signedIn {
            // A shortcut may surface login but must never initiate authorization.
            if !fromShortcut { startLogin(usingCode:false) }
        }
        else if account.checkingAccess || needsInitialCheck { return }
        else if account.skydiveAccessDenied {
            guard !fromShortcut else { return }
            Task { await recheckDeniedAccess() }
        }
        else if account.availability == .unavailable { confirmAccountSwitch = true }
        else if account.needsAccessDecision { Task { await checkAccess(.retry) } }
        else if !canStart { problem = ""; setup = true }
        else if fromShortcut && !shortcutConsent { SkyPhoneAnalytics.gate(.share); share = true }
        else { startSession() }
    }

    private func cancelCellularStartup() {
        reconnect?.cancel()
        cellularStep = nil
        problem = "If you went offline, turn off Airplane Mode or turn Cellular Data back on."
        if reconnect == nil && !model.closing && !live.active && (model.hasSession || model.discoveryActive) {
            reconnect = Task { @MainActor in
                defer { reconnect = nil }
                await model.stop()
            }
        }
    }

    private func continueCellularStartup() {
        guard let step = cellularStep, reconnect == nil, phase == .active, !live.active else { return }
        cellularMessage = ""
        reconnect = Task { @MainActor in
            defer { reconnect = nil }
            let path = await CellularStartup.Path.sample()
            guard !Task.isCancelled, cellularStep == step else {
                if !model.closing && !live.active { await model.stop() }
                return
            }
            guard phase == .active else { return }
            guard step.accepts(path) else {
                cellularMessage = step == .pause
                    ? "Stay in Airplane Mode with Wi-Fi off, or turn off Cellular Data. Then retry."
                    : "Once you’re back online, tap Start sharing again."
                return
            }
            guard account.signedIn, !account.checkingAccess, !account.busy,
                  !account.skydiveAccessDenied, !account.needsAccessDecision, !needsInitialCheck,
                  !model.backgrounded, !live.active else {
                cellularStep = nil
                problem = "If you went offline, turn off Airplane Mode or turn Cellular Data back on."
                if !model.closing && !live.active { await model.stop() }
                return
            }

            if step == .resume {
                cellularStep = nil
                guard model.readyToStream, model.localConnection.status == .connected else {
                    restoreFailed = true
                    problem = "Phone control was interrupted. Tap Start sharing to reconnect."
                    if !model.closing { await model.stop() }
                    return
                }
                if path == .cellular { model.allowCellularRestart() }
                model.checkVPNReachability()
                let meter = Task { await account.usage() }
                live.start(model,account,meter:meter,tappedAt:ProcessInfo.processInfo.systemUptime)
                return
            }

            // Restore only the previously approved local route. Never prompt
            // for a different VPN or launch voice during the offline step.
            do {
                guard model.localConnection.status == .connected else { throw GlideReconnectError.tunnel }
                try await model.restorePhone()
                guard !Task.isCancelled, phase == .active, !model.backgrounded,
                      cellularStep == .pause, model.readyToStream else { throw CancellationError() }
                cellularStep = .resume
            } catch {
                cellularStep = nil
                problem = "Turn off Airplane Mode or turn Cellular Data back on. Join Wi-Fi and try again."
                if !model.closing && !live.active { await model.stop() }
            }
        }
    }

    private func startSession(checkNotifications: Bool = true) {
        guard cellularStep == nil, canStart else { return }
        if !sawGuide {
            sharingGuide = true
            return
        }
        guard reconnect == nil, !live.active, account.signedIn, !account.skydiveAccessDenied, !account.needsAccessDecision, !needsInitialCheck else { return }
        problem = ""
        restoreFailed = false
        live.clearSessionMessage()
        reconnect = Task { @MainActor in
            defer { reconnect = nil }
            if checkNotifications && alwaysNotify {
                let settings = await UNUserNotificationCenter.current().notificationSettings()
                guard !Task.isCancelled, phase == .active else { return }
                if settings.authorizationStatus == .notDetermined {
                    explainNotifications = true
                    return
                }
            }
            SkyPhoneAnalytics.gate(.start)
            let tap = ProcessInfo.processInfo.systemUptime
            do {
                guard !Task.isCancelled else { return }
                let meter = Task { await account.usage() }
                do {
                    if try await !model.resumeCellularLink() {
                        try await model.restorePhone {
                            let accepted = await vpnChoice.confirm()
                            if !accepted && !Task.isCancelled { recovery = .vpn }
                            return accepted
                        }
                    }
                }
                catch { meter.cancel(); throw error }
                guard !Task.isCancelled, phase == .active, !model.backgrounded,
                      account.signedIn, !account.skydiveAccessDenied else {
                    meter.cancel()
                    if !model.closing { await model.stop() }
                    return
                }
                live.start(model,account,meter:meter,tappedAt:tap)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                SkyPhoneAnalytics.gate(.blocked, reason:.restoreFailed)
                defer { restoreFailed = !problem.isEmpty && !Task.isCancelled }
                if let issue = error as? DiscoveryIssue {
                    if issue == .verificationFailed,
                       let id = UserDefaults.standard.string(forKey:"glide.lastPhone"),
                       CellularStartup.eligible(await model.verification(for:id)?.1),
                       await CellularStartup.Path.sample() == .cellular,
                       !Task.isCancelled, phase == .active, !model.backgrounded,
                       model.localConnection.status == .connected, !live.active {
                        cellularMessage = ""
                        cellularStep = .pause
                        return
                    }
                    // Only persist a failure after ruling out cellular recovery.
                    guard !Task.isCancelled else { return }
                    if let step = PhoneSetupRecovery(issue:issue) { recovery = step }
                    else { problem = issue.guidance }
                    return
                }
                switch error as? GlideReconnectError {
                case .pairing, .choose: setup = true
                case .tunnel: recovery = .vpn
                case .network: problem = "Check Wi-Fi and SkyPhone’s Local Network permission, then try again."
                case .busy: problem = "Phone control is busy. Try again in a moment."
                default:
                    switch model.lastFailure {
                    case .peerAuthenticationFailed, .pairingRejected: recovery = .pairAgain
                    case .needsPairing, .corruptPairingRecord:
                        problem = "SkyPhone couldn’t verify your pairing. Open Settings, then Phone control to pair again."
                    case .developerImageUnavailable, .developerImageIncompatible:
                        problem = "Open Settings → Phone control → Reconnect → Prepare iPhone to install the developer image."
                    case .developerModeDisabled: problem = "Turn on Developer Mode in Settings under Privacy & Security."
                    case .secureConnectionFailed: recovery = .verification
                    case .deviceLocked: problem = "Unlock this iPhone and try again."
                    default: problem = "SkyPhone couldn’t reach this iPhone. Check Wi-Fi and tap Start to retry."
                    }
                }
            }
        }
    }

    private func openLiveReply() {
        if let note = live.unreadUpdate ?? live.note {
            live.markUpdateRead()
            if let saved = inbox.items.first, saved.note == note { inbox.open(saved.id) }
            else { expandedReply = PresentedReply(text:note.text) }
        } else {
            inbox.open(inbox.items.first?.id)
        }
    }

    private var sessionControls: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing:10)) : AnyLayout(HStackLayout(spacing:10))
        return layout {
            if live.connected {
                Button {
                    if live.paused { live.resumeFromButton(model) } else { live.pause() }
                } label: {
                    Label(live.needsUnmute ? "Unmute and resume" : live.paused ? "استئناف" : "إيقاف مؤقت",
                          systemImage:live.paused ? "play.fill" : "pause.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal,20).padding(.vertical,10)
                        .frame(minWidth:100,minHeight:46)
                        .background(blue.opacity(0.08),in:Capsule())
                        .contentShape(Capsule())
                }
            }
            Button {
                live.stop(allowCellularRestart:true)
            } label: {
                Label("إيقاف",systemImage:"stop.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal,20).padding(.vertical,10)
                    .frame(minWidth:100,minHeight:46)
                    .background(blue.opacity(0.08),in:Capsule())
                    .contentShape(Capsule())
            }
            .accessibilityLabel("إنهاء الجلسة")
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 690 || textSize >= .xxLarge
            let replySpacing = compact ? 20.0 : min(56,geo.size.height * 0.07)
            let prioritizeVPNCheck = showVPNWarning && account.signedIn && model.possibleVPNConflict
            let primaryTitle = prioritizeVPNCheck ? (model.checkingVPN ? "جارٍ التحقق…" : "إعادة التحقق") : actionTitle
            let content = VStack(spacing:0) {
                HStack(spacing:8) { Image(systemName:"sparkle.magnifyingglass").foregroundStyle(proAccent); Text("SkyPhone AI").fontWeight(.bold); Text("PRO").font(.caption2.weight(.heavy)).foregroundStyle(proAccent) }.font(.title2).padding(.top,compact ? 16 : 26)
                    .frame(maxWidth:.infinity)
                    .overlay(alignment:.topLeading) {
                        if account.signedIn {
                            Button { inbox.open() } label: {
                                Image(systemName:"bubble.left.and.text.bubble.right").font(.title3).padding(12)
                            }.accessibilityLabel("الردود").padding(.top,14).disabled(reconnect != nil)
                        } else if choosingLogin {
                            Button { showSignInDetails = true } label: {
                                Image(systemName:"info.circle").font(.title3)
                                    .frame(width:44,height:44).contentShape(Rectangle())
                            }.accessibilityLabel("حول تسجيل الدخول").padding(.top,14)
                        }
                    }
                    .overlay(alignment:.topTrailing) {
                        Button { settings = true } label: {
                            Image(systemName:"gearshape").font(.title3)
                                .frame(width:44,height:44)
                                .contentShape(Rectangle())
                        }.accessibilityLabel("الإعدادات")
                        .padding(.top,14).disabled(account.busy || account.checkingAccess || reconnect != nil)
                    }
                if !showsReply {
                    Spacer(minLength:compact ? 12 : 30)
                }
                let d = min(orbSize,geo.size.width*0.46,geo.size.height*(compact ? 0.15 : 0.25))
                if showVPNWarning {
                    Image("LaunchBloom").resizable().frame(width:d * 0.8,height:d * 0.8)
                        .overlay(alignment:.bottomTrailing) {
                            Image(systemName:"network.slash").font(.title2.bold())
                                .foregroundStyle(ink).padding(10)
                                .background(Color(red:1,green:0.93,blue:0.78),in:Circle())
                                .overlay { Circle().strokeBorder(.white,lineWidth:2) }
                        }.accessibilityHidden(true)
                } else {
                    SkydiveBloom(size:d,listening:live.streaming,
                                 visible:!setup && !settings && page == nil && !share && !account.busy && !confirmAccountSwitch)
                        .scaleEffect(reduceMotion ? 1 : (live.streaming ? 1.055 : (live.active || reconnect != nil ? 0.96 : 1)))
                        .animation(reduceMotion ? nil : .spring(duration:0.45,bounce:0.19),value:live.streaming)
                        .animation(reduceMotion ? nil : .easeInOut(duration:0.22),value:live.active || reconnect != nil)
                        .overlay(alignment:.bottomTrailing) {
                            if connectedBeforeSetup {
                                Image(systemName:"checkmark.circle.fill")
                                    .symbolRenderingMode(.palette).foregroundStyle(.white,Color(red:0.05,green:0.54,blue:0.35))
                                    .font(.system(size:d * 0.27)).padding(3).background(.white,in:Circle())
                                    .accessibilityHidden(true)
                            } else if (account.skydiveAccessDenied || account.availability == .unavailable) && !live.active {
                                let badgeSize = d * 0.23
                                Image(systemName:"xmark")
                                    .font(.system(size:badgeSize * 0.39,weight:.bold))
                                    .foregroundStyle(Color(red:0.48,green:0.27,blue:0.05))
                                    .frame(width:badgeSize,height:badgeSize)
                                    .background(Color(red:1,green:0.93,blue:0.78),in:Circle())
                                    .overlay { Circle().strokeBorder(.white,lineWidth:2) }
                                    .padding([.trailing,.bottom],d * 0.05)
                                    .accessibilityHidden(true)
                            }
                        }
                        .modifier(SkydiveArrival(size:d, viewport:geo.size, insets:geo.safeAreaInsets, skip:skipArrival))
                        .zIndex(1)
                        .padding(.vertical,showsReply ? replySpacing : 0)
                }
                Text(title)
                    .font(showsReply ? .headline : .system(size:30,weight:.bold))
                    .tracking(showsReply ? 0 : -0.9)
                    .frame(maxWidth:showsReply ? 320 : nil,alignment:showsReply ? .leading : .center)
                    .padding(.top,showsReply ? 0 : compact ? 16 : 40)
                    .contentTransition(.opacity)
                    .animation(reduceMotion ? nil : .easeInOut(duration:0.2),value:title)
                let subtitleText = Text(verbatim:subtitle)
                    .contentTransition(.opacity)
                    .animation(reduceMotion ? nil : .easeInOut(duration:0.2),value:subtitle)
                    .font(.body).lineSpacing(3).foregroundStyle(ink.opacity(0.73))
                    .multilineTextAlignment(showsReply ? .leading : .center)
                    .frame(maxWidth:320,alignment:showsReply ? .leading : .center)
                    .fixedSize(horizontal:false,vertical:true)
                Group {
                    if showsReply {
                        let reply = subtitleText
                            .privacySensitive()
                            .accessibilityIdentifier("session-reply")
                        if textSize.isAccessibilitySize {
                            reply
                        } else {
                            ViewThatFits(in:.vertical) {
                                reply
                                ScrollView { reply }.frame(maxWidth:320)
                            }
                            .frame(maxHeight:geo.size.height * 0.26)
                        }
                    } else {
                        subtitleText
                    }
                }.padding(.top,12)
                if account.signedIn && account.skydiveAccessDenied && !account.busy &&
                    !live.active && reconnect == nil {
                    Link(
                        "معرفة الحسابات المدعومة",
                        destination: URL(string:"https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows")!
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight:44)
                }
                if let update = live.unreadUpdate {
                    Button(action:openLiveReply) {
                        Label(update.kind == .help ? "مراجعة طلب المساعدة" : "قراءة آخر رد",
                              systemImage:"envelope.badge.fill")
                    }.buttonStyle(.bordered).padding(.top,10)
                }
                if live.active && returnedFromSession && (!alwaysNotify || !live.bannersAvailable) {
                    Button("هل الإشعارات لا تظهر؟") { showNotifications = true }
                        .font(.subheadline).padding(.top,8)
                }
                if !account.code.isEmpty {
                    Text(account.code).font(.title2.monospaced().bold()).privacySensitive().padding(.vertical,14)
                    Button {
                        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier:account.code]],
                            options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(120)])
                        copied = true
                        page = ApprovalPage(url:URL(string:"https://auth.openai.com/codex/device")!)
                    } label: {
                        Label("نسخ الرمز وفتح OpenAI",systemImage:"doc.on.doc")
                    }.buttonStyle(.borderedProminent)
                } else if account.busy || account.checkingAccess {
                    ProgressView().padding(.top,16)
                }
                if !live.active && !account.busy && reconnect == nil {
                    if !problem.isEmpty { Text(problem).foregroundStyle(.red).padding(.top,16) }
                    else if showVPNWarning {
                        VPNRecoveryActions(model:model, showCheckAgain: !prioritizeVPNCheck) {
                            model.clearVPNWarning()
                            model.localConnection.disconnect()
                            Task { await model.stop() }
                        }
                    }
                    else if !resumingSetup && !account.requiresAccessRecheck && !live.message.isEmpty && account.signedIn && !account.skydiveAccessDenied {
                        Text(live.message).font(.subheadline).foregroundStyle(.secondary).padding(.top,14)
                    }
                }
                if !live.active && !account.busy && reconnect == nil && cellularStep == nil {
                    proDashboard.padding(.top,20)
                }
                Spacer(minLength:compact ? 16 : 28)
                if connectedBeforeSetup || resumingSetup {
                    Label("الشاشة والميكروفون متوقفان.",systemImage:"lock.fill")
                        .font(.footnote).foregroundStyle(ink.opacity(0.75)).padding(.bottom,20)
                }
                if live.speech.playing {
                    Button("إيقاف التحدث") { live.speech.interrupt() }.frame(minHeight:44)
                } else if !live.active && account.signedIn && canStart && reconnect == nil && !showVPNWarning &&
                    !account.skydiveAccessDenied && !account.needsAccessDecision && !account.requiresAccessRecheck {
                    SpeakRepliesSwitch(speech: live.speech)
                    if live.speech.enabled { ReplyVolumeWarning() }
                }
                if live.active {
                    if live.speech.enabled { ReplyVolumeWarning() }
                    sessionControls
                } else {
                    Button {
                        if prioritizeVPNCheck { model.checkVPNReachability() }
                        else if let reconnect { SkyPhoneAnalytics.gate(.blocked, reason:.restoreCancelled); reconnect.cancel() }
                        else if account.busy { login?.cancel() }
                        else { beginSharing(fromShortcut:false) }
                    } label: {
                        HStack(spacing:10) {
                            if prioritizeVPNCheck || account.skydiveAccessDenied {
                                Image(systemName:"arrow.clockwise").font(.title3.weight(.semibold))
                            } else if account.availability == .unavailable {
                                Image(systemName:"person.crop.circle").font(.title3.weight(.semibold))
                            } else if reconnect == nil && !account.busy && !account.needsAccessDecision && account.signedIn && canStart {
                                Image(systemName:"waveform").font(.title3.weight(.semibold))
                            }
                            Text(primaryTitle).font(.headline)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal,20).padding(.vertical,15)
                        .frame(maxWidth:.infinity,minHeight:60)
                        .background {
                            Capsule().fill(LinearGradient(colors:[Color(red:0.07,green:0.42,blue:0.92),blue,Color(red:0.18,green:0.23,blue:0.78)],
                                startPoint:.topLeading,endPoint:.bottomTrailing))
                                .overlay(Capsule().strokeBorder(.white.opacity(0.24),lineWidth:1))
                                .shadow(color:blue.opacity(0.20),radius:14,y:7)
                        }
                        .contentShape(Capsule())
                    }.buttonStyle(.plain).frame(maxWidth:380)
                    .disabled(account.checkingAccess || needsInitialCheck || (prioritizeVPNCheck && model.checkingVPN))
                    if prioritizeVPNCheck {
                        Button("المحاولة على أي حال") { beginSharing(fromShortcut:false) }
                            .frame(minHeight:44)
                    } else if account.skydiveAccessDenied && !account.checkingAccess && !account.busy {
                        Button("تبديل حساب ChatGPT") {
                            SkyPhoneAnalytics.gate(.blocked, reason:.accessDenied)
                            confirmAccountSwitch = true
                        }.frame(minHeight:44)
                    } else if account.needsAccessDecision && !account.checkingAccess {
                        if account.availability == .unavailable {
                            Button("إعادة التحقق") { Task { await checkAccess(.retry) } }
                                .frame(minHeight:44)
                        } else if account.requiresAccessRecheck || account.accessFailure == .unauthorized {
                            Button("تبديل حساب ChatGPT") { confirmAccountSwitch = true }
                                .frame(minHeight:44)
                        } else {
                            Button("المتابعة بدون التحقق") {
                                account.continueWithoutCheck()
                                if !canStart { setup = true }
                            }.frame(minHeight:44)
                        }
                    }
                }
                if !live.active && choosingLogin {
                    Button("تسجيل الدخول برمز بدلاً من ذلك") { startLogin(usingCode:true) }
                        .font(.subheadline).frame(minHeight:44).padding(.top,8)
                    if canStart {
                        Button("اختبار التحكم بالهاتف") { localTest = true }.frame(minHeight:44)
                    }
                } else if offerSessionTest {
                    Button("اختبار التحكم بالهاتف") { self.localTest = true }
                        .frame(minHeight:44)
                        .accessibilityIdentifier("session.testPhoneControl")
                } else if connectedBeforeSetup {
                    Button("استخدام حساب مختلف") { confirmAccountSwitch = true }.frame(minHeight:44)
                }
                if !live.active && reconnect == nil && account.signedIn && canStart {
                    Button("كيفية مشاركة الشاشة") { sharingGuide = true }.font(.footnote)
                }
                if live.streaming {
                    Label(live.speech.speakerMuted ? "مشاركة الشاشة · الميكروفون متوقف" : "مشاركة الشاشة والميكروفون مع OpenAI",systemImage:"dot.radiowaves.left.and.right")
                        .font(.footnote).foregroundStyle(ink.opacity(0.75)).padding(.top,18)
                } else if !live.active && account.signedIn && canStart && reconnect == nil && !account.skydiveAccessDenied && !account.needsAccessDecision {
                    if showAccessConfirmation && live.issue == nil && !showVPNWarning {
                        accessConfirmation.padding(.top,18).transition(.opacity)
                    } else {
                        Text(live.issue == nil && !showVPNWarning ? "يمكنك الإيقاف المؤقت أو إنهاء الجلسة في أي وقت" : "يمكن لـChatGPT سماعك ورؤية شاشتك أثناء الجلسة.").font(.footnote).foregroundStyle(ink.opacity(0.67))
                            .padding(.top,18)
                    }
                }
                Color.clear.frame(height:compact ? 12 : 30).accessibilityHidden(true)
            }.padding(.horizontal,24)
            if !live.active || offerSessionTest || choosingLogin || resumingSetup || connectedBeforeSetup || account.skydiveAccessDenied || account.needsAccessDecision || showVPNWarning || textSize.isAccessibilitySize || (UIDevice.current.userInterfaceIdiom == .pad && compact) {
                ScrollView { content.frame(minHeight:geo.size.height) }
                    .scrollBounceBehavior(.basedOnSize)
            } else {
                content.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .coordinateSpace(name:"home")
        .task(id:account.availability) {
            guard account.availability == .available else {
                showAccessConfirmation = false
                return
            }
            withAnimation(reduceMotion ? nil : .spring(duration:0.3,bounce:0.18)) {
                showAccessConfirmation = true
            }
            AccessibilityNotification.Announcement("تم تأكيد صلاحية Skydive").post()
            do { try await Task.sleep(for:.seconds(2)) } catch { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration:0.25)) {
                showAccessConfirmation = false
            }
        }
        .multilineTextAlignment(.center).foregroundStyle(ink).tint(blue)
        .background(LinearGradient(colors:[proBackground, colorScheme == .dark ? Color(red:0.10,green:0.16,blue:0.24) : .white],startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea())
        .accessibilityHidden(vpnChoice.presented || cellularStep != nil)
        .allowsHitTesting(!vpnChoice.presented && cellularStep == nil)
        .overlay {
            if let cellularStep {
                CellularStartupView(step:cellularStep, working:reconnect != nil, message:cellularMessage,
                                    cancel:cancelCellularStartup, proceed:continueCellularStartup)
                    .task(id:cellularStep) {
                        // Do not hold a local screen session indefinitely if the
                        // owner walks away before turning data back on.
                        guard cellularStep == .resume else { return }
                        do { try await Task.sleep(for:.seconds(90)) } catch { return }
                        guard !Task.isCancelled, self.cellularStep == .resume else { return }
                        cancelCellularStartup()
                    }
            } else if vpnChoice.presented {
                NavigationStack {
                    VPNConflictScreen(offerDownload: false) { allow in
                        vpnChoice.resolve(allow && phase == .active)
                    }
                }
            }
        }
        .onChange(of: phase) { _, next in
            if next != .active { model.endCellularRestart() }
            if next == .background {
                vpnChoice.resolve(false)
                if cellularStep != nil { cancelCellularStartup() }
            }
        }
        .onDisappear {
            vpnChoice.resolve(false)
            if cellularStep != nil { cancelCellularStartup() }
        }
        .sensoryFeedback(.impact(weight:.light,intensity:0.75),trigger:live.connected) { was, now in !was && now }
        .sensoryFeedback(.impact(weight:.medium,intensity:0.85),trigger:live.connected) { was, now in was && !now }
        .onOpenURL { url in
            if url == SkydiveAttributes.replyURL { openLiveReply() }
        }
        .onChange(of:live.active) { _, active in
            if !active { returnedFromSession = false }
        }
        .onChange(of:account.signedIn) { _, signedIn in
            if !signedIn {
                restoreFailed = false
                inbox.presented = false
                inbox.clear()
                live.clearSessionMessage()
                model.endCellularRestart()
            }
        }
        .sheet(isPresented:$sharingGuide, onDismiss:{
            guard continueFromGuide else { return }
            continueFromGuide = false
            guard phase == .active && !live.active else { return }
            sawGuide = true
            beginSharing(fromShortcut:false)
        }) {
            SharingGuide { continueFromGuide = true }
        }
        .sheet(isPresented:$inbox.presented) { ReplyHistory(live:live,inbox:inbox) }
        .sheet(isPresented:$showSignInDetails) {
            NavigationStack {
                ScrollView {
                    VStack(alignment:.leading,spacing:18) {
                        Text("SkyPhone تطبيق غير رسمي. قد تطلب OpenAI الموافقة على وصول Codex.")
                        Text("يتحقق SkyPhone من صلاحية Skydive ويحفظ الدخول في سلسلة المفاتيح حتى تسجيل الخروج.")
                        Text("تسجيل الدخول لا يشارك الشاشة ولا يشغّل الميكروفون.")
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(24)
                }
                .navigationTitle("حول تسجيل الدخول").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("تم") { showSignInDetails = false } }
            }.presentationBackground(Color(uiColor:.systemBackground))
            .presentationDetents([.medium,.large])
        }
        .sheet(item:$expandedReply) { reply in
            NavigationStack {
                ScrollView {
                    Text(verbatim:reply.text).privacySensitive().multilineTextAlignment(.leading)
                        .frame(maxWidth:.infinity,alignment:.leading).padding()
                }.navigationTitle("SkyPhone").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("تم") { expandedReply = nil } }
                    .safeAreaInset(edge:.bottom) {
                        if live.active {
                            Button("إنهاء الجلسة") {
                                live.stop()
                                expandedReply = nil
                            }.padding()
                        }
                    }
            }.presentationDetents([.medium,.large])
        }
        .sheet(isPresented:$showNotifications) {
            NavigationStack {
                SessionNotifications()
                    .toolbar { Button("تم") { showNotifications = false } }
            }.presentationDetents([.medium,.large])
        }
        .sheet(isPresented:$chessShortcut) {
            NavigationStack { ChessPracticePro().toolbar { Button("تم") { chessShortcut = false } } }
        }
        .sheet(isPresented:$controlShortcut) {
            NavigationStack { ScrollView { GlidePanel(model:model).padding() }.navigationTitle("التحكم الذكي").toolbar { Button("تم") { controlShortcut = false } } }
        }
        .sheet(isPresented:$settings) {
            SkydiveSettings(model:model,account:account,live:live)
                .onDisappear { if !account.signedIn { problem = "" } }
        }
        .sheet(isPresented:$localTest) { PhoneTapCheck(model:model) }
        .sheet(isPresented:$setup,onDismiss:{ finishingSetup = false }) {
            NavigationStack {
                if finishingSetup {
                    NotificationSetup { setup = false }
                } else {
                    PhoneSetup(model:model,continueToNotifications:account.signedIn ? { finishingSetup = true } : nil)
                }
            }
        }
        .onChange(of:account.browserURL) { _, url in
            page = url.map { ApprovalPage(url:$0) }
        }
        .onChange(of:account.busy) { _, busy in
            if !busy { page = nil }
        }
        .sheet(item:$page,onDismiss:{
            if account.browserURL != nil { login?.cancel() }
        }) { browser in
            ApprovalBrowser(url:browser.url).ignoresSafeArea()
        }
        .alert("Switch ChatGPT account?",isPresented:$confirmAccountSwitch) {
            Button("تسجيل الخروج",role:.destructive) {
                do {
                    try account.logout()
                    shortcutConsent = false
                    problem = ""
                } catch {
                    problem = error.localizedDescription
                }
            }
            Button("إلغاء",role:.cancel) {}
        } message: {
            Text("سجّل الخروج ثم اربط حساباً يدعم Skydive في ChatGPT.")
        }
        .sheet(isPresented:$explainNotifications) {
            NavigationStack {
                NotificationSetup {
                    explainNotifications = false
                    resumeAfterNotifications = true
                }
            }
        }
        .alert("Allow sharing from the Start SkyPhone shortcut?",isPresented:$share) {
            Button("بدء الاستماع") { SkyPhoneAnalytics.gate(.consent); shortcutConsent = true; startSession() }
            Button("إلغاء",role:.cancel) { SkyPhoneAnalytics.gate(.blocked, reason:.sharingCancelled) }
        } message: {
            Text("في كل تشغيل للاختصار يُطلب منك الموافقة على مشاركة الشاشة. عند الموافقة، تتلقى OpenAI الميكروفون والشاشة بالكامل، بما فيها الإشعارات الظاهرة، حتى الإيقاف المؤقت أو إنهاء الجلسة.")
        }
        .onChange(of:SkydiveLaunch.shared.pending,initial:true) { _,_ in handleShortcut() }
        .onChange(of:phase,initial:true) { _, phase in
            if phase == .active {
                live.returnedToApp()
                SkyPhoneAnalytics.recordAppOpened()
                account.restoreIfNeeded()
                if needsInitialCheck && !account.checkingAccess {
                    Task {
                        guard needsInitialCheck else { return }
                        await checkAccess(.restored)
                    }
                }
            }
        }
        // SwiftUI may publish .inactive after the process has already
        // backgrounded. Request at UIKit's earlier edge when possible.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            if model.pairing { model.prepareForSettings() }
        }
        .onChange(of:phase) { _, phase in
            if phase == .background {
                resumeAfterNotifications = false
                returnedFromSession = live.streaming
                reconnect?.cancel()
                live.background(true)
            }
            if phase == .active {
                account.restoreIfNeeded()
                if model.chatGPTUnreachable { model.checkVPNReachability() }
            }
            if phase == .inactive && model.pairing {
                model.prepareForSettings()
            } else {
                model.sceneChanged(isBackground:phase == .background, streamingAudio:live.streaming)
            }
            if phase == .active { handleShortcut() }
        }
        // iOS can return the permission result before the scene becomes active.
        .onChange(of:resumeAfterNotifications && phase == .active) { _, ready in
            guard ready else { return }
            resumeAfterNotifications = false
            startSession(checkNotifications:false)
        }
    }
}

private struct SkydiveSettings: View {
    let model: ProbeModel
    let account: GlideAccount
    let live: GlideLive
    @Environment(\.dismiss) private var dismiss
    @AppStorage("skydive.shareConsent.v2") private var shortcutConsent = false
    @AppStorage("pro.appearance") private var appearance = "system"
    @State private var confirmSignOut = false
    @State private var enteringReviewCode = false
    @State private var incorrectReviewCode = false
    @State private var reviewCode = ""
    private let configuredReviewCode = Bundle.main.object(forInfoDictionaryKey: "SkyPhoneReviewCode") as? String ?? ""

    @State private var logoutError = false
    @State private var destination: Destination?
    @AppStorage("glide.connectedOnce") private var returning = false
    private enum Destination: String, Identifiable {
        case phone, usage, reviewerDemo, tapCheck
        var id: String { rawValue }
    }

    private func settingLabel(_ title: String, icon: String, color: Color, disclosure: Bool = false) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            Text(title).foregroundStyle(.primary)
            Spacer(minLength: 0)
            if disclosure {
                Image(systemName: "chevron.right")
                    .font(.footnote.bold())
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("المظهر") {
                    Picker("نمط العرض", selection:$appearance) {
                        Text("حسب النظام").tag("system")
                        Text("فاتح").tag("light")
                        Text("داكن").tag("dark")
                    }
                }
                if live.streaming {
                    Section {
                        Label("مشاركة الشاشة والميكروفون مع OpenAI",systemImage:"dot.radiowaves.left.and.right")
                    }
                }
                Section("أدوات Pro") {
                    NavigationLink { ChessPracticePro() } label: {
                        settingLabel("تدريب الشطرنج · Stockfish", icon: "checkerboard.rectangle", color: .green)
                    }.disabled(live.active)
                }
                Section {
                    Button { destination = .phone } label: {
                        settingLabel("التحكم بالهاتف", icon: "iphone", color: .blue, disclosure: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(live.active || account.skydiveAccessDenied || account.needsAccessDecision ||
                              account.needsInitialCheck(returning:returning))
                    NavigationLink {
                        Form {
                            Section("إعداد زر الإجراءات") {
                                Text("1. افتح إعدادات الآيفون واختر زر الإجراءات.")
                                Text("2. انتقل إلى الاختصار ثم اختر تحديد اختصار.")
                                Text("3. ابحث عن Start SkyPhone واختره.")
                            }
                            Section {
                                Text("اضغط مطولاً زر الإجراءات لفتح SkyPhone. افتح قفل الآيفون إذا طُلب منك ذلك.")
                                Text("Once set up, this starts sharing your screen and microphone with OpenAI. The shortcut asks for confirmation the first time.")
                            }
                        }.navigationTitle("زر الإجراءات")
                    } label: {
                        settingLabel("زر الإجراءات", icon: "button.vertical.left.press", color: .indigo)
                    }
                    Button { destination = .usage } label: {
                        settingLabel("الاستخدام والسجل", icon: "chart.bar.fill", color: .teal, disclosure: true)
                    }
                    .buttonStyle(.plain)
                } header: {
                    Text("عام")
                } footer: {
                    if live.active {
                        Text("أوقف الجلسة لاستخدام التحكم أو فحوص الجهاز أو تسجيل الخروج.")
                    }
                }
                Section {
                    NavigationLink { SessionNotifications() } label: {
                        settingLabel("الإشعارات", icon: "bell.fill", color: .red)
                    }
                    NavigationLink { MicrophoneCheck() } label: {
                        settingLabel("اختبار الميكروفون", icon: "mic.fill", color: .pink)
                    }
                    .disabled(live.active)
                    Button { destination = .tapCheck } label: {
                        settingLabel("اختبار التحكم بالهاتف", icon: "iphone.gen3.radiowaves.left.and.right", color: .blue, disclosure: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(live.active)
                } header: {
                    Text("فحص الجهاز")
                } footer: {
                    Text("اختبر التقاط الشاشة ولمسة واحدة داخل SkyPhone باستخدام VPN المحلي، دون بدء جلسة ChatGPT.")
                }
                Section("Clipboard") {
                    Text("To paste longer text or emoji, SkyPhone saves what you copied briefly on this iPhone. It tries to put it back unless you copy something new.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if account.signedIn {
                    if shortcutConsent {
                        Section {
                            Button("Ask next time I use the shortcut") { shortcutConsent = false }
                        } footer: {
                            Text("This only affects the Start SkyPhone shortcut. You still approve screen sharing each time.")
                        }
                    }
                    Section {
                        Button("تسجيل الخروج",role:.destructive) { confirmSignOut = true }
                            .disabled(live.active)
                    }
                }
                if !configuredReviewCode.isEmpty && !account.signedIn {
                    Section("Help") {
                        Button("Enter review code") {
                            reviewCode = ""
                            enteringReviewCode = true
                        }
                    }
                }
                if let endpoint = SendFeedback.endpoint {
                    Section {
                        NavigationLink {
                            SendFeedback(endpoint: endpoint, pairingSummary: model.pairingSummary)
                        } label: {
                            settingLabel("إرسال ملاحظات", icon: "bubble.left.fill", color: .indigo)
                        }
                    }
                }
                Section {
                    let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—"
                    let build = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "—"
                    VStack(spacing: 5) {
                        Link(destination: URL(string: "https://skyphone.anandxyz.chatgpt.site/")!) {
                            HStack(spacing: 6) {
                                Image("SkydiveMark").resizable().frame(width: 18, height: 18)
                                Text("SkyPhone").fontWeight(.semibold)
                                Image(systemName: "arrow.up.right").font(.caption2.bold())
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("SkyPhone website")
                        Text("Version \(version) · Build \(build)")
                        Text("تطبيق غير رسمي للاستخدام الشخصي.")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background {
                LinearGradient(colors: [.blue.opacity(0.11), .clear], startPoint: .top, endPoint: .center)
                    .background(Color(uiColor: .systemGroupedBackground))
                    .ignoresSafeArea()
            }
            .navigationTitle("الإعدادات")
            .toolbar { Button("تم") { dismiss() } }
            .sheet(item:$destination) { item in
                switch item {
                case .phone: NavigationStack { PhoneSetup(model:model) }
                case .usage: RunDetails(diagnostics:live.diagnostics,account:account)
                case .reviewerDemo: ReviewerDemo(model:model)
                case .tapCheck: PhoneTapCheck(model: model)
                }
            }
            .alert("Enter review code",isPresented:$enteringReviewCode) {
                SecureField("Review code",text:$reviewCode)
                    .keyboardType(.asciiCapable)
                Button("Open demo") {
                    if reviewCode.trimmingCharacters(in:.whitespacesAndNewlines) == configuredReviewCode {
                        destination = .reviewerDemo
                    } else {
                        incorrectReviewCode = true
                    }
                    reviewCode = ""
                }
                Button("إلغاء",role:.cancel) { reviewCode = "" }
            }
            .alert("Incorrect review code",isPresented:$incorrectReviewCode) {
                Button("موافق",role:.cancel) {}
            }
            .confirmationDialog("Sign out of SkyPhone?",isPresented:$confirmSignOut,titleVisibility:.visible) {
                Button("تسجيل الخروج",role:.destructive) {
                    do { try account.logout(); shortcutConsent = false; dismiss() }
                    catch { logoutError = true }
                }
            }
            .alert("Couldn’t sign out",isPresented:$logoutError) {
                Button("موافق",role:.cancel) {}
            } message: { Text("Unlock your iPhone and try again.") }
        }
        .multilineTextAlignment(.leading)
    }
}

private struct RunDetails: View {
    let diagnostics: GlideDiagnostics
    let account: GlideAccount
    @State private var usage: AccountUsage?
    @State private var loading = true
    @State private var measuring = true
    @State private var history: [GlideReport] = []
    @State private var selected = 0
    @State private var confirmDelete = false

    private func label(_ index: Int) -> String {
        let stamp = history[index].startedAt?.formatted(date:.abbreviated,time:.standard) ?? "Earlier run"
        return index == 0 ? "Latest · " + stamp : stamp
    }
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                if account.signedIn {
                    Section("Account usage") {
                        if let usage {
                            ForEach(usage.windows.indices,id:\.self) { i in
                                let window = usage.windows[i]
                                VStack(alignment:.leading,spacing:5) {
                                    LabeledContent(window.label,value:window.remaining + " left")
                                    ProgressView(value:100-window.used_percent,total:100)
                                    Text("Resets " + Date(timeIntervalSince1970:Double(window.reset_at)).formatted(date:.abbreviated,time:.shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } else if loading { ProgressView() }
                        else { Text("Account limits unavailable. Pull down to retry.") }
                    }
                }
                if history.indices.contains(selected) {
                    let run = history[selected]
                    Section("Session history") {
                        Picker("Run",selection:$selected) {
                            ForEach(history.indices,id:\.self) { i in Text(label(i)).tag(i) }
                        }.pickerStyle(.navigationLink)
                        if let build = run.build { LabeledContent("Build",value:build) }
                        LabeledContent("Actions delivered",value:String(run.accepted))
                        LabeledContent("Commands declined",value:String(run.declined))
                        let helps = run.actions.filter { $0.notice == .help }
                        if let last = helps.last {
                            let resumed = run.actions.contains { $0.atMs > last.atMs && $0.result == .accepted }
                            LabeledContent("Help shown",value:String(helps.count))
                            LabeledContent("Input after last Help",value:resumed ? "Yes" : "None")
                        }
                        if let last = run.performance?.lastInputMs {
                            LabeledContent("Time after last input",value:String(format:"%.1f s",Double(max(0,run.durationMs-last))/1000))
                        }
                        if let timeouts = run.performance?.navigationTimeouts {
                            LabeledContent("Screen update timeouts",value:String(timeouts))
                        }
                    }

                    Section {
                        LabeledContent("Time sharing",value:"\(run.sharingMs/1000) s")
                        if let changes = run.usageChange, !changes.isEmpty {
                            ForEach(changes.indices,id:\.self) { i in
                                let change = changes[i]
                                let label = change.seconds == 604800 ? "Weekly" : "\(change.seconds/3600) hour"
                                LabeledContent(label,value:change.points == 0 ? "No visible change" : String(format:"%.2f%% used",change.points))
                            }
                        } else if measuring && selected == 0 { Text("Checking account change…").foregroundStyle(.secondary) }
                        else { Text("No comparable usage readings yet.").foregroundStyle(.secondary) }
                    } header: { Text("الاستخدام التقديري") }
                    footer: { Text("Based on account changes during the run. Other sessions, rounding and delayed updates can affect this estimate.") }

                    if let perf = run.performance {
                        Section {
                            if let span = perf.inputSpanMs {
                                LabeledContent("First to last input",value:String(format:"%.2f s",Double(span)/1000))
                            }
                            if let frames = perf.navigationFrames, frames > 0 {
                                LabeledContent("Screen update after navigation",value:"\((perf.navigationDelayMs ?? 0)/frames) ms avg")
                            }
                            if let packets = perf.audioPackets {
                                LabeledContent("Audio packets sent",value:String(packets))
                                LabeledContent("Video packets sent",value:String(perf.videoPackets ?? 0))
                                if let signal = perf.signalDetected {
                                    LabeledContent("WebRTC signal",value:signal ? "Detected" : "Silent")
                                }
                                if let signal = perf.microphoneSignal {
                                    LabeledContent("Microphone signal",value:signal ? "Detected" : "Silent")
                                }
                                if let count = perf.audioRestarts {
                                    LabeledContent("Microphone retries",value:String(count))
                                }
                            }
                            if let taps = perf.tapFrames, taps > 0 {
                                LabeledContent("Screen update after tap",value:"\((perf.tapDelayMs ?? 0)/taps) ms avg")
                            }
                            if let moving = perf.movingFrames {
                                LabeledContent("Moving frames held back",value:String(moving))
                            }
                            if let hits = perf.settleLimitHits {
                                LabeledContent("Scroll waits reaching 2 seconds",value:String(hits))
                            }
                            LabeledContent("Stale commands blocked",value:String(run.actions.filter { $0.result == .oldView }.count))
                            LabeledContent("Command batches",value:String(perf.batches))
                            LabeledContent("Waiting for frames",value:"\(perf.frameWaitMs) ms")
                            LabeledContent("Wait commands",value:String(format:"%.2f s",Double(perf.sleepMs)/1000))
                            LabeledContent("Average frame processing",value:"\(perf.renderMs/max(1,perf.rendered)) ms")
                            LabeledContent("Duplicate frames skipped",value:String(perf.skipped))
                        } header: { Text("الأداء") }
                        footer: { Text("Frame processing includes resizing and duplicate checks. Input timing excludes startup and the final voice reply.") }
                    }
                    Section("Session") {
                        LabeledContent("End reason",value:run.end?.rawValue ?? "Incomplete report")
                        if let code = run.serviceCode {
                            LabeledContent("Service error",value:code)
                            if let matched = run.errorReferencesLastReply {
                                LabeledContent("Error references last reply",value:matched ? "Yes" : "No")
                            }
                            if let ms = run.errorAfterReplyMs {
                                LabeledContent(ms < 0 ? "Error before reply" : "Error after reply",value:"\(abs(ms)) ms")
                            }
                            if let ms = run.errorQueueMs { LabeledContent("Error queued",value:"\(ms) ms") }
                        }
                        LabeledContent("Duration",value:"\(run.durationMs/1000) s")
                        if let ms = run.phoneSetupMs { LabeledContent("إعداد الهاتف",value:"\(ms) ms") }
                        if let ms = run.firstSoundMs { LabeledContent("Start to first sound",value:"\(ms) ms") }
                        if let ms = run.connectionMs { LabeledContent("Live connection",value:"\(ms) ms") }
                        LabeledContent("Audio interruptions",value:String(run.interruptions))
                        LabeledContent("Screen frames per second",value:String(format:"%.1f",run.fps))
                        LabeledContent("Average frame age",value:"\(run.meanFrameAgeMs) ms")
                        LabeledContent("Control stalls",value:String(run.stalls))
                    }
                    Section("Timeline · newest first") {
                        if run.omitted > 0 { Text("\(run.omitted) earlier events omitted") }
                        ForEach(run.actions.indices.reversed(),id:\.self) { i in
                            let action = run.actions[i]
                            RunEventRow(action:action)
                        }
                    }
                    Section {
                        Button("حذف السجل",role:.destructive) { confirmDelete = true }
                            .confirmationDialog("Delete all local session reports?",isPresented:$confirmDelete,titleVisibility:.visible) {
                                Button("حذف جميع التقارير",role:.destructive) {
                                    do { try diagnostics.delete(); dismiss() } catch { failed = true }
                                }
                            }
                        if failed { Text("Couldn’t delete the report.") }
                    } footer: {
                        Text("The last 20 runs stay on this iPhone. Reports contain timing and action categories, never screenshots, audio, typed text or replies.")
                    }
                } else {
                    Text("لا يوجد تقرير بعد. ستُحفظ نتائج جلستك التالية هنا.")
                }
            }
            .navigationTitle("الاستخدام والسجل")
            .task {
                history = diagnostics.history()
                usage = await account.usage()
                loading = false
                await diagnostics.waitForUsage()
                history = diagnostics.history()
                measuring = false
            }
            .refreshable { usage = await account.usage() }
            .toolbar { Button("تم") { dismiss() } }
        }
    }
}

private struct RunEventRow: View {
    let action: GlideReport.Action
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(action.notice?.rawValue.capitalized ?? action.kind.rawValue.capitalized)
                    .font(.subheadline.weight(.medium))
                if let scroll = action.scroll { Text(scroll.rawValue).font(.caption) }
                Spacer()
                Text(String(format:"%.2f s",Double(action.atMs)/1000)).monospacedDigit()
            }
            if action.notice == nil {
                Text("\(action.result.rawValue) · \(action.durationMs) ms")
                if let link = action.link { Text(link.label) }
                if let pickup = action.pickupMs, let service = action.serviceMs {
                    Text("Pickup \(pickup) ms · App service \(service) ms")
                }
                if let ms = action.screenMs { Text("Screen updated in \(ms) ms") }
                if action.timedOut == true { Text("Screen update timed out").foregroundStyle(.orange) }
                if let delay = action.queueMs, delay > 0 { Text("Queued for \(delay) ms") }
            }
        }.font(.caption).foregroundStyle(.secondary)
    }
}

private struct PhoneTapCheck: View {
    @State private var vpnChoice = VPNChoice(.tap)
    @AppStorage(PhoneSetupRecovery.key) private var recovery = PhoneSetupRecovery.none
    @AppStorage("glide.lastPhone") private var lastPhone: String?
    let model: ProbeModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var target = ProbeTargetControl()
    @State private var running = false
    @State private var passed = false
    @State private var status = ""
    @State private var interrupted = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    ProbeTargetButton(control: target, activated: passed, usesBloom: true) {
                        if running { model.testTargetActivated() }
                    }
                    .frame(width: 148, height: 148)
                    .overlay(alignment: .bottomTrailing) {
                        if passed {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 42))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .green)
                                .transition(.scale.combined(with: .opacity))
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.3), value: passed)
                    VStack(spacing: 8) {
                        Text(passed ? "نجح الاختبار" : "فحص الشاشة واللمس")
                            .font(.title.bold())
                        if !passed {
                            Text(running ? "SkyPhone reads this code automatically. There’s nothing to enter."
                                         : "Keep your iPhone upright. SkyPhone will tap the logo once. Don’t tap it yourself.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    // Keep the challenge legible for screen verification.
                    if running && !passed {
                        Text(model.challenge)
                            .font(.system(size: 30, weight: .bold, design: .monospaced))
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .padding(.vertical, 12).padding(.horizontal, 14)
                            .background(.background, in: RoundedRectangle(cornerRadius: 16))
                    }
                    if !status.isEmpty {
                        Text(status).accessibilityIdentifier("settings.tapResult")
                    }
                }
                .padding(24)
                .padding(.top, 36)
                .multilineTextAlignment(.center)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 12) {
                    Text("تبقى لقطة الشاشة على هذا الآيفون. يستخدم هذا الفحص VPN المحلي دون تشغيل ChatGPT.")
                        .foregroundStyle(.secondary).font(.footnote)
                    Button {
                        passed = false
                        interrupted = false
                        running = true
                    } label: {
                        Text(running ? "Testing…" : (passed ? "إعادة الاختبار" : "تشغيل الاختبار"))
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 56)
                            .foregroundStyle(.white)
                            .background(Color(red: 0.14, green: 0.35, blue: 0.88), in: RoundedRectangle(cornerRadius: 20))
                    }
                    .opacity(running || phase != .active ? 0.6 : 1)
                    .disabled(running || phase != .active)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .multilineTextAlignment(.center)
            }
            .background(LinearGradient(colors: [.cyan.opacity(0.12), .blue.opacity(0.06), .clear],
                                        startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .navigationTitle("اختبار التحكم بالهاتف")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("تم") { dismiss() }.disabled(running) }
            .inlineVPNChoice(vpnChoice)
        }
        .interactiveDismissDisabled(running)
        .onChange(of: phase) { _, next in
            if running && next != .active {
                interrupted = true
                model.cancelSelfTap()
            }
        }
        .onDisappear { if running { model.cancelSelfTap() } }
        .task(id: running) {
            if running { await check() }
        }
    }

    private func check() async {
        enum TapCheckError: Error { case noFrame }
        defer { running = false }
        guard !model.testing, !model.pairing, !model.closing, model.agentRun?.active != true else {
            status = "Finish the current session before testing."
            return
        }
        SkyPhoneAnalytics.tapCheck("started")
        defer { SkyPhoneAnalytics.tapCheck(passed ? "verified" : (interrupted ? "interrupted" : "failed")) }
        let verificationPhone = recovery == .verification ? lastPhone : nil
        let previousStart = model.localConnection.manualStartGeneration
        status = "Connecting to this iPhone…"
        do {
            try await model.restorePhone(confirmSwitch:vpnChoice.confirm)
            try Task.checkCancellation()
            // Only retry a missing marker, which fails before input submission.
            // A newly delivered frame can still contain the previous sheet.
            let testedSession = model.session?.id
            let challenge = model.challenge
            let deadline = ContinuousClock.now.advanced(by: .seconds(6))
            for attempt in 0..<3 {
                let start = Date()
                for _ in 0..<40 {
                    if interrupted || ContinuousClock.now >= deadline ||
                        (model.latestFrame?.metadata.receivedAt ?? .distantPast) > start { break }
                    try await Task.sleep(for: .milliseconds(50))
                }
                guard !interrupted, phase == .active, !Task.isCancelled,
                      model.challenge == challenge else { throw CancellationError() }
                guard ContinuousClock.now < deadline,
                      let received = model.latestFrame?.metadata.receivedAt, received > start else {
                    throw TapCheckError.noFrame
                }
                status = "Checking screen and touch…"
                model.runSelfTap(target: target)
                while model.testing && !interrupted && ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(50))
                }
                guard !interrupted, !Task.isCancelled else { throw CancellationError() }
                guard !model.testing, !model.selfTapPassed, attempt < 2,
                      model.lastSelfTapBlocker == "markerNotFound" else { break }
            }
            if model.testing {
                status = "The check timed out. No tap was verified."
            } else if model.selfTapPassed {
                // A voluntary test can resolve the same phone's failed verification.
                // Never dismiss a newer pairing or VPN request.
                if recovery == .verification, let verificationPhone, lastPhone == verificationPhone,
                   let testedSession, model.session?.id == testedSession,
                   model.session?.device.id.rawValue == verificationPhone,
                   model.challenge == challenge, phase == .active, !model.closing {
                    recovery = .none
                }
                passed = true
                status = "Screen and touch verified inside SkyPhone. Other apps haven’t been tested."
            } else if model.lastSelfTapBlocker == "markerNotFound" {
                status = "Couldn’t read the test code. No tap was sent. Try again."
            } else {
                status = model.lastSelfTapBlocker == nil ? "Couldn’t verify a tap. Try again." : model.message
            }
        } catch is CancellationError {
            status = "Check interrupted. Keep SkyPhone open and try again."
        } catch TapCheckError.noFrame {
            status = "No new screen image arrived. Keep SkyPhone open and try again."
        } catch {
            status = "Couldn’t connect. Check Phone control and try again."
        }
        model.cancelSelfTap()
        if !model.closing { await model.stop() }
        // A successful tap hands a working route to Start sharing. Never
        // tear down a reused route or a profile restored on cold launch.
        if !passed && model.localConnection.manualStartGeneration != previousStart {
            model.clearVPNWarning()
            model.localConnection.disconnect()
        }
    }
}

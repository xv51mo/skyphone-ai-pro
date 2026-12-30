import SwiftUI
import CellUse

struct GlidePanel: View {
    let model: ProbeModel
    @State private var vision = false
    @State private var command = "مرر للأسفل"
    @State private var key = ""
    @State private var confirm = false
    @FocusState private var editing: Bool
    private var normalizedCommand: String {
        guard !vision else { return command }
        let input = command.trimmingCharacters(in: .whitespacesAndNewlines)
        switch input {
        case "مرر للأسفل", "مرر للأسفل قليلاً", "انزل": return "Scroll down"
        case "مرر للأعلى", "اصعد": return "Scroll up"
        default:
            for (prefix, translated) in [("تحقق واضغط ", "Verify Tap "), ("اضغط ", "Tap "), ("اكتب ", "Type ")] {
                if input.hasPrefix(prefix) { return translated + String(input.dropFirst(prefix.count)) }
            }
            return input
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("وضع التحكم", selection: $vision) {
                Text("محلي").tag(false)
                Text("رؤية OpenAI").tag(true)
            }.pickerStyle(.segmented)
            Text("ماذا تريدني أن أفعل؟").font(.title2.bold())
            TextField("اكتب أو أمْلِ أمراً", text: $command, axis: .vertical)
                .lineLimit(1...4).focused($editing).textFieldStyle(.roundedBorder)
            if vision {
                SecureField("مفتاح OpenAI API", text: $key)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .textFieldStyle(.roundedBorder).privacySensitive().focused($editing)
                Text("حتى 3 إجراءات. كل خطوة تُرسل أمرك ولقطة شاشة كاملة إلى OpenAI. تُطبق رسوم API. استخدم شاشات اختبار غير حساسة فقط؛ قد تخطئ اللمسات.")
            } else {
                HStack {
                    ForEach(["مرر للأسفل", "تحقق واضغط General", "اكتب Hello"], id: \.self) { sample in
                        Button(sample) { command = sample }.buttonStyle(.bordered).controlSize(.small)
                    }
                }
                Text("جرّب مرر للأسفل، مرر للأعلى، اضغط متبوعاً باسم ظاهر وفريد، أو تحقق واضغط للتحقق من الاسم في لقطتين قبل النقرة. أمر اكتب يقبل حتى 32 حرفاً من ASCII. تبقى الصور على الهاتف في الوضع المحلي.")
            }
            Text("جهّز التطبيق المستهدف أولاً، ثم انتقل إليه خلال 4 ثوانٍ من البدء. ارجع هنا للإيقاف.")
                .font(.callout.bold())
            if let run = model.agentRun {
                Text("\(run.report.runner.status.rawValue.capitalized) · \(run.report.runner.acceptedInputCount) inputs accepted").bold()
                if let reason = run.report.runner.stopReason { Text(reason) }
                Text(model.glideStatus)
                Text("أغلق هذه النافذة وأعد الاتصال لتشغيل مهمة أخرى.")
            } else {
                Button {
                    editing = false
                    confirm = true
                } label: {
                    Label("بدء المهمة", systemImage: "play.fill").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(!model.canArmControlDemo || (vision ? key.isEmpty || command.isEmpty : GlideCommand.local(normalizedCommand) == nil && LabelAgent.label(normalizedCommand) == nil && VerifiedLabelAgent.label(normalizedCommand) == nil))
                if !model.canArmControlDemo { Text("ارجع إلى إعداد الهاتف للاتصال.").foregroundStyle(.secondary) }
            }
        }
        .font(.subheadline)
        .padding().background(.indigo.opacity(0.07), in: RoundedRectangle(cornerRadius: 22))
        .confirmationDialog(vision ? "هل تسمح بإرسال لقطات الشاشة إلى OpenAI وتنفيذ 3 إجراءات كحد أقصى؟" : "هل تسمح بتنفيذ إجراء واحد في التطبيق التالي؟", isPresented: $confirm, titleVisibility: .visible) {
            Button("البدء والانتقال للتطبيق") {
                model.armGlide(goal: normalizedCommand, key: vision ? key.trimmingCharacters(in: .whitespacesAndNewlines) : nil)
                key = ""
            }
        }
    }
}

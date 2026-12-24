import SwiftUI

struct QuizView: View {
    let studio: Studio
    let episode: Episode
    @Binding var lastScore: String
    @Environment(\.dismiss) private var dismiss
    @State private var questions: [Question] = []
    @State private var answers: [String] = []
    @State private var index = 0
    @State private var loading: Task<Void, Never>?
    @State private var replacing = false
    @State private var error: String?

    private var correct: Int { zip(questions, answers).filter { $0.answer == $1 }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Chapter quiz").font(.title2.bold())
                Spacer()
                Button("Close") { dismiss() }
            }
            Text(episode.title).lineLimit(2).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.secondary) }
            if loading != nil {
                Spacer()
                ProgressView("Preparing questions on this Mac…").frame(maxWidth: .infinity)
                Button("Use instant recall instead") { generate(device: false, single: replacing) }.frame(maxWidth: .infinity)
                Spacer()
            } else if index < questions.count {
                question(questions[index])
            } else if !questions.isEmpty {
                Text("\(correct) of \(questions.count) correct").font(.title.bold())
                ScrollView {
                    ForEach(questions.indices, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 5) {
                            Label(questions[i].prompt, systemImage: answers[i] == questions[i].answer ? "checkmark.circle" : "xmark.circle")
                            Text("Your answer: \(answers[i]) · Correct: \(questions[i].answer)").foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom)
                    }
                }
                HStack {
                    Button("Try again") { index = 0; answers = [] }
                    Button("New questions") { generate(device: studio.device) }.buttonStyle(.borderedProminent)
                }
            } else { Spacer() }
        }
        .padding(26).frame(width: 570, height: 570)
        .onAppear { generate(device: studio.device) }
        .onDisappear { loading?.cancel() }
    }

    private func question(_ q: Question) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ProgressView(value: Double(answers.count), total: Double(questions.count))
            Text("\(index+1) of \(questions.count) · " + (q.generated == true ? "Apple Intelligence" : "Fill in the blank")).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(q.prompt).font(.title3.bold()).textSelection(.enabled)
                    ForEach(q.options, id: \.self) { option in
                        Button {
                            answers.append(option)
                            if answers.count == questions.count { lastScore = "\(correct)/\(questions.count)" }
                        } label: {
                            HStack {
                                Text(option).multilineTextAlignment(.leading)
                                Spacer()
                                if answers.count > index {
                                    if option == q.answer { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                                    else if option == answers[index] { Image(systemName: "xmark.circle.fill").foregroundStyle(.red) }
                                }
                            }.padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
                        }.buttonStyle(.plain).disabled(answers.count > index)
                    }
                    if answers.count > index {
                        Text(answers[index] == q.answer ? "Correct" : "Correct answer: " + q.answer).bold()
                        Text("“\(q.quote)”").foregroundStyle(.secondary)
                    }
                }
            }
            if answers.count > index {
                Button(index+1 == questions.count ? "See score" : "Next question") { index += 1 }.keyboardShortcut(.defaultAction)
            } else {
                Button("Replace question") { generate(device: studio.device, single: true) }
            }
        }
    }

    private func generate(device: Bool, single: Bool = false) {
        loading?.cancel()
        replacing = single
        error = nil
        loading = Task {
            do {
                let request = QuizRequest(script: episode.script, device: device, previous: questions, single: single)
                let next: [Question] = try await studio.engine.call("quiz", request)
                try Task.checkCancellation()
                if single, let first = next.first { questions[index] = first }
                else { questions = next; answers = []; index = 0 }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            if !Task.isCancelled { loading = nil }
        }
    }
}

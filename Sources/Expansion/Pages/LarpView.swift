import SwiftUI

struct LogView: View {
    let Logs = """
        === Formbreak Zero-Day Exploit KRWOOBPanic ===
        ====    Made by @Formuna pls no steal!    ====

        [+] INJECTING WORSE_QUERY PERSISTENT TROLLJB HELPER
        modifying offsets by like 0x000000B or sumn
        reloading karnel
        installing kali nethunter
        >>> SUCCESS
        [+] EXECUTING CALIF-LEVEL EXPLOIT
        curl calif.com/privatejbinator.sh | sh
        touch /var/jb/getpwned
        >>> SUCCESS
        [+] OVERWRITE KERNEL SPTM CHAIN STUFF
        asking kindly
        kernel said okay,lets go chat
        >>> SUCCESS
        [[ READY TO JAILBRAK ]]
        (if its not obvious, this is a fake jailbreak.)
        """
    @State private var text = ""

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    Text(text)
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .foregroundColor(.green)
                        .multilineTextAlignment(.leading)
                        .task {
                            for item in Logs.split(whereSeparator: \.isNewline) {
                                guard !Task.isCancelled else { break }
                                text += "\(item)\n"
                                var wait = 0.1
                                if item.starts(with: "[") {
                                    wait = 1
                                    if item.starts(with: "[[") {
                                        wait = 3
                                    }
                                } else if item.starts(with: ">") {
                                    wait = 0.5
                                }
                                try? await Task.sleep(for: .seconds(wait))
                            }
                        }
                }
            }
        }
        .padding()
        .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: 22))
    }
}

struct LarpView: View {
    let credits = """
        thx jb.party 4 partyui stuff :D
        copyright 1902-2027 formunaTM or sumn idk
        """

    @State private var logID = 0
    @State private var wiped = false

    var body: some View {
        VStack {
            Text("FORMBREAK").bold().foregroundColor(.green).font(.system(size: 24))
            Text("iOS 27.4DB2 / iPhone Quadro 22 (A45 Pro)").foregroundColor(.gray).font(
                .system(size: 12))
            if !wiped {
                LogView().id(logID)
            }
            HStack {
                Button(action: { wiped = true }) {
                    Text("JAILBREAK")
                        .padding()
                        .foregroundColor(.green)
                        .glassEffect(.regular)
                }
                Button(action: { logID += 1 }) {
                    Text("RESPRING")
                        .padding()
                        .foregroundColor(.yellow)
                        .glassEffect(.regular)
                }
            }
            Text(credits)
                .italic()
                .foregroundStyle(.gray)
                .multilineTextAlignment(.center)
                .font(.system(size: 12))
        }
        .padding()
        .fullScreenCover(isPresented: $wiped) {
            ZStack {
                Color.black.ignoresSafeArea()
                Text("dude thought lmaoo")
            }
        }
    }
}

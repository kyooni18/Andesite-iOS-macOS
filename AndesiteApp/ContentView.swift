import SwiftUI
import AndesiteMarkdownUI

struct ContentView: View {
    @State private var markdown = """
        # Andesite

        Write **Markdown** here, just like in Segno.

        - Live formatting
        ```
        Code blocks
        ```
        - LaTeX
        """

    var body: some View {
        SegnoMarkdownEditor("Write Markdown…", text: $markdown)
            .frame(minWidth: 340, minHeight: 280)
    }
}

#Preview {
    ContentView()
}

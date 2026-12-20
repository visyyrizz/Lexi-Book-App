import SwiftUI

/// A 2:3 book-shaped frame that fills with any content.
struct CoverFrame<Content: View>: View {
    var cornerRadius: CGFloat = 8
    @ViewBuilder let content: Content

    var body: some View {
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay { content }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(.black.opacity(0.08), lineWidth: 0.5))
    }
}

/// A saved cover, or a generated one when the book has no image.
struct BookCoverView: View {
    let title: String
    let data: Data?
    var cornerRadius: CGFloat = 8

    var body: some View {
        CoverFrame(cornerRadius: cornerRadius) {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                PlaceholderCover(title: title)
            }
        }
    }
}

/// A cover loaded from the network, shown with a placeholder while loading.
struct RemoteCoverView: View {
    let url: URL
    let title: String
    var cornerRadius: CGFloat = 8

    var body: some View {
        CoverFrame(cornerRadius: cornerRadius) {
            AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                case .failure: PlaceholderCover(title: title)
                default: ZStack { Color(.tertiarySystemFill); ProgressView() }
                }
            }
        }
    }
}

/// Generated cover: a warm gradient chosen from the title, with the title set in serif.
struct PlaceholderCover: View {
    let title: String

    private var hue: Double {
        let sum = title.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return [0.03, 0.08, 0.55, 0.62, 0.95, 0.42][sum % 6]
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [Color(hue: hue, saturation: 0.55, brightness: 0.85),
                                        Color(hue: hue, saturation: 0.75, brightness: 0.55)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Rectangle().fill(.black.opacity(0.12)).frame(width: geo.size.width * 0.05)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(title)
                    .font(.system(size: max(10, geo.size.width * 0.13), weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.5)
                    .padding(geo.size.width * 0.12)
            }
        }
    }
}

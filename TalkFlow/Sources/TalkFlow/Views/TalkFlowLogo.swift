import SwiftUI

struct TalkFlowLogo: View {
    var size: CGFloat = 28
    @Environment(\.colorScheme) var colorScheme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * (6.0 / 32.0))
                .fill(colorScheme == .dark ? Color(nsColor: .controlBackgroundColor) : Color(red: 232/255, green: 236/255, blue: 241/255))
                .frame(width: size, height: size)
            
            GeometryReader { geo in
                let scale = geo.size.width / 32.0
                
                Path { path in
                    // Left outer wave arc: M 8,11 A 7.5,7.5 0 0,0 8,21
                    path.move(to: CGPoint(x: 8 * scale, y: 11 * scale))
                    path.addQuadCurve(to: CGPoint(x: 8 * scale, y: 21 * scale), control: CGPoint(x: 1.5 * scale, y: 16 * scale))
                }
                .stroke(Color(red: 148/255, green: 163/255, blue: 184/255), style: StrokeStyle(lineWidth: 1.2 * scale, lineCap: .round))
                
                Path { path in
                    // Left inner wave arc: M 11,13 A 4.5,4.5 0 0,0 11,19
                    path.move(to: CGPoint(x: 11 * scale, y: 13 * scale))
                    path.addQuadCurve(to: CGPoint(x: 11 * scale, y: 19 * scale), control: CGPoint(x: 7.0 * scale, y: 16 * scale))
                }
                .stroke(Color(red: 100/255, green: 116/255, blue: 139/255), style: StrokeStyle(lineWidth: 1.2 * scale, lineCap: .round))
                
                Path { path in
                    // Right outer wave arc: M 24,11 A 7.5,7.5 0 0,1 24,21
                    path.move(to: CGPoint(x: 24 * scale, y: 11 * scale))
                    path.addQuadCurve(to: CGPoint(x: 24 * scale, y: 21 * scale), control: CGPoint(x: 30.5 * scale, y: 16 * scale))
                }
                .stroke(Color(red: 148/255, green: 163/255, blue: 184/255), style: StrokeStyle(lineWidth: 1.2 * scale, lineCap: .round))
                
                Path { path in
                    // Right inner wave arc: M 21,13 A 4.5,4.5 0 0,1 21,19
                    path.move(to: CGPoint(x: 21 * scale, y: 13 * scale))
                    path.addQuadCurve(to: CGPoint(x: 21 * scale, y: 19 * scale), control: CGPoint(x: 25.0 * scale, y: 16 * scale))
                }
                .stroke(Color(red: 100/255, green: 116/255, blue: 139/255), style: StrokeStyle(lineWidth: 1.2 * scale, lineCap: .round))
                
                // Center mic block: rect x="14" y="10" width="4" height="7" rx="2"
                RoundedRectangle(cornerRadius: 2 * scale)
                    .fill(colorScheme == .dark ? Color.white : Color(red: 15/255, green: 23/255, blue: 42/255))
                    .frame(width: 4 * scale, height: 7 * scale)
                    .position(x: 16 * scale, y: 13.5 * scale)
                
                Path { path in
                    // Mic stand: M 11,13.5 C 11,16 12.5,17.5 16,17.5 C 19.5,17.5 21,16 21,13.5
                    path.move(to: CGPoint(x: 11 * scale, y: 13.5 * scale))
                    path.addCurve(to: CGPoint(x: 21 * scale, y: 13.5 * scale),
                                  control1: CGPoint(x: 11 * scale, y: 17.5 * scale),
                                  control2: CGPoint(x: 21 * scale, y: 17.5 * scale))
                    
                    // Stand vertical line: line x1="16" y1="17.5" x2="16" y2="21"
                    path.move(to: CGPoint(x: 16 * scale, y: 17.5 * scale))
                    path.addLine(to: CGPoint(x: 16 * scale, y: 21 * scale))
                    
                    // Stand base line: line x1="13" y1="21" x2="19" y2="21"
                    path.move(to: CGPoint(x: 13 * scale, y: 21 * scale))
                    path.addLine(to: CGPoint(x: 19 * scale, y: 21 * scale))
                }
                .stroke(colorScheme == .dark ? Color.white : Color(red: 15/255, green: 23/255, blue: 42/255), style: StrokeStyle(lineWidth: 1.5 * scale, lineCap: .round))
            }
            .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
    }
}

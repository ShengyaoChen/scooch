import AppKit

/// Menu row with a width slider for one monitor, in percent.
final class WidthSlider: NSView {
    let slider: NSSlider
    private let valueLabel = NSTextField(labelWithString: "")
    private let onChange: (Int) -> Void
    private var pending: Timer?

    init(title text: String, percent: Int, onChange: @escaping (Int) -> Void) {
        slider = NSSlider(value: Double(percent), minValue: Double(WidthSettings.range.lowerBound),
                          maxValue: Double(WidthSettings.range.upperBound), target: nil, action: nil)
        self.onChange = onChange
        super.init(frame: NSRect(x: 0, y: 0, width: 230, height: 46))
        autoresizingMask = .width

        let title = NSTextField(labelWithString: text)
        title.lineBreakMode = .byTruncatingTail // long monitor names
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        title.font = .menuFont(ofSize: 0)
        valueLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        slider.target = self
        slider.action = #selector(moved)
        slider.setAccessibilityLabel(text == "Width" ? text : "Width on \(text)")
        for v in [title, valueLabel, slider] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 30), // in line with the other items' text
            title.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            title.trailingAnchor.constraint(lessThanOrEqualTo: valueLabel.leadingAnchor, constant: -8),
            valueLabel.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
            slider.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            slider.trailingAnchor.constraint(equalTo: valueLabel.trailingAnchor),
            slider.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
        ])
        updateLabel()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private var percent: Int { Int(slider.doubleValue.rounded()) }

    private func updateLabel() {
        valueLabel.stringValue = "\(percent)%"
        slider.setAccessibilityValueDescription("\(percent) percent")
    }

    /// The number follows the knob at once; the windows follow when it pauses, because
    /// resizing other apps on every pixel of movement would stutter.
    @objc private func moved() {
        updateLabel()
        pending?.invalidate()
        let timer = Timer(timeInterval: 0.12, repeats: false) { [self] _ in onChange(percent) }
        RunLoop.main.add(timer, forMode: .common) // also runs while the menu is open
        pending = timer
    }
}

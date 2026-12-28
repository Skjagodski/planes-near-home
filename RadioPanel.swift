import AppKit

final class RadioPanel: NSWindowController, NSTextFieldDelegate {
    private let presets = [("Approach / Departure","119.055"),("Approach / Departure","121.205"),("Arrival","118.405"),("Arrival","126.680"),("Tower 04/22 · 18L/36R","119.230"),("Tower 18C/36C","118.105"),("Tower 18R/36L","118.280"),("Arrival Information","132.980")]
    private let heading = NSTextField(labelWithString:"Choose a Schiphol channel")
    private let popup = NSPopUpButton(), custom = NSTextField(), port = NSTextField()
    private let preview = NSTextField(wrappingLabelWithString:""), state = NSTextField(wrappingLabelWithString:"Disconnected.")
    private let tune = NSButton(title:"Tune",target:nil,action:nil), check = NSButton(title:"Test connection (read only)",target:nil,action:nil)
    private var plane: String?, busy = false
    init() {
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:580,height:600),styleMask:[.titled,.closable],backing:.buffered,defer:false)
        window.title = "Radio — Planes Near Home \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") — IC-R8600";window.isReleasedWhenClosed = false
        super.init(window:window)
        let stack = NSStackView();stack.orientation = .vertical;stack.alignment = .leading;stack.spacing = 14;stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo:window.contentView!.leadingAnchor,constant:24),stack.trailingAnchor.constraint(equalTo:window.contentView!.trailingAnchor,constant:-24),stack.topAnchor.constraint(equalTo:window.contentView!.topAnchor,constant:24),stack.bottomAnchor.constraint(lessThanOrEqualTo:window.contentView!.bottomAnchor,constant:-24)])
        UserDefaults.standard.removeObject(forKey:"schipholProfileEnabled")
        heading.font = .systemFont(ofSize:20,weight:.semibold)
        let explanation = NSTextField(wrappingLabelWithString:"Choose a channel manually. Flight data does not identify the active voice channel. Click Tune to change frequency.")
        popup.addItems(withTitles:presets.map { "\($0.0) — channel \($0.1)" });popup.target = self;popup.action = #selector(presetChanged)
        custom.placeholderString = "Custom channel, e.g. 119.055 (optional)";custom.delegate = self
        let connection = NSTextField(labelWithString:"SDR-Receiver on this Mac · Hamlib port:")
        port.stringValue = String(UserDefaults.standard.integer(forKey:"radioPort")==0 ? 4532 : UserDefaults.standard.integer(forKey:"radioPort"));port.delegate = self
        check.target = self;check.action = #selector(testConnection);tune.target = self;tune.action = #selector(tuneRadio);tune.keyEquivalent = ""
        let buttons = NSStackView(views:[check,tune]);buttons.orientation = .horizontal;buttons.spacing = 12
        let note = NSTextField(wrappingLabelWithString:"First recall an airband memory in SDR-Receiver (AM, 6 kHz, fast AGC, squelch off). Tune changes only the frequency. Manage audio in SDR-Receiver. Schiphol presets from LVNL, 24 Dec 2026. Channels may change.")
        note.font = .systemFont(ofSize:11);note.textColor = .secondaryLabelColor
        for view in [heading,explanation,popup,custom,preview,connection,port,buttons,state,note] as [NSView] { stack.addArrangedSubview(view) }
        for view in [explanation,popup,custom,preview,state,note] as [NSView] { view.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive = true }
        port.widthAnchor.constraint(equalToConstant:90).isActive = true
        state.heightAnchor.constraint(greaterThanOrEqualToConstant:46).isActive = true
        updatePreview()
    }
    required init?(coder:NSCoder) { fatalError() }
    func setPlane(_ name: String?) { plane = name;heading.stringValue = name.map { "Radio for \($0)" } ?? "Choose a Schiphol channel";updatePreview() }
    @objc private func presetChanged() { custom.stringValue = "";updatePreview() }
    func controlTextDidChange(_ obj:Notification) { updatePreview() }
    private func channel() throws -> AirChannel { try AirChannel(custom.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? presets[popup.indexOfSelectedItem].1 : custom.stringValue) }
    private func updatePreview() {
        do { let c = try channel();preview.stringValue = String(format:"Channel %@ → %.6f MHz · receiver settings retained",c.label,Double(c.hz)/1_000_000) } catch { preview.stringValue = error.localizedDescription }
        tune.isEnabled = !busy && (try? channel()) != nil
        check.isEnabled = !busy;popup.isEnabled = !busy;custom.isEnabled = !busy;port.isEnabled = !busy
    }
    @objc private func testConnection() { perform(tuning:false) }
    @objc private func tuneRadio() { perform(tuning:true) }
    private func perform(tuning:Bool) {
        guard !busy,let number = Int(port.stringValue),(1...65535).contains(number) else { state.stringValue = "Enter a valid port number.";return }
        guard let c = try? channel() else { return }
        UserDefaults.standard.set(number,forKey:"radioPort")
        busy = true;updatePreview();state.stringValue = tuning ? "Tuning and verifying…" : "Reading frequency and mode…"
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result: Result<RadioState,Error> = Result { let link = try RadioLink(port:number);return try tuning ? link.tune(c) : link.readState() }
            DispatchQueue.main.async {
                guard let self = self else { return };self.busy = false;self.updatePreview()
                switch result {
                case .success(let value):self.state.stringValue = (tuning ? "Tuning verified:\n" : "Connected:\n")+value.description
                case .failure(let error):self.state.stringValue = error.localizedDescription
                }
            }
        }
    }
}

//
//  HomeViewController.swift
//  CGScanKit
//
//  Created by cubegao on 2026/12/06.
//
//  Copyright (c) 2026 cubegao <cubegao@outlook.com>
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//

import CGScanKit
import PhotosUI
import UIKit

final class HomeViewController: UITableViewController {

    private struct DemoItem {
        let title: String
        let subtitle: String
        let iconName: String
        let iconColor: UIColor
        let action: () -> Void
    }

    private lazy var usageItems: [DemoItem] = [
        DemoItem(title: L10n("demo.btn.default_ui"),
                 subtitle: L10n("demo.sub.default_ui"),
                 iconName: "qrcode.viewfinder",
                 iconColor: .systemGreen) { [weak self] in
            self?.handleDefaultScanner()
        },
        DemoItem(title: L10n("demo.btn.custom_ui"),
                 subtitle: L10n("demo.sub.custom_ui"),
                 iconName: "viewfinder.circle.fill",
                 iconColor: .systemBlue) { [weak self] in
            self?.handleCustomUIScanner()
        },
        DemoItem(title: L10n("demo.btn.camera_stream"),
                 subtitle: L10n("demo.sub.camera_stream"),
                 iconName: "video.fill",
                 iconColor: .systemIndigo) { [weak self] in
            self?.handleCameraStream()
        },
        DemoItem(title: L10n("demo.btn.photo"),
                 subtitle: L10n("demo.sub.photo"),
                 iconName: "photo.fill",
                 iconColor: .systemOrange) { [weak self] in
            self?.handlePickPhoto()
        },
    ]

    private lazy var showcaseItems: [DemoItem] = [
        DemoItem(title: L10n("demo.btn.debug_demo"),
                 subtitle: L10n("demo.sub.debug_demo"),
                 iconName: "viewfinder.rectangular",
                 iconColor: .systemTeal) { [weak self] in
            self?.handleDebugDemo()
        },
    ]

    private var resultText: String = ""
    private var needsReloadResult = false

    init() {
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "CGScanKit"
        navigationController?.navigationBar.prefersLargeTitles = true
        navigationItem.largeTitleDisplayMode = .always
        resultText = L10n("demo.waiting")

        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "ActionCell")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "ResultCell")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if needsReloadResult {
            needsReloadResult = false
            tableView.reloadData()
        }
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int {
        3
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return usageItems.count
        case 1: return showcaseItems.count
        default: return 1
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return L10n("demo.section.usage")
        case 1: return L10n("demo.section.showcase")
        default: return "Result"
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 2 ? "CGScanKit v\(CGScanner.sdkVersion)" : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 || indexPath.section == 1 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "ActionCell", for: indexPath)
            let item = indexPath.section == 0 ? usageItems[indexPath.row] : showcaseItems[indexPath.row]
            var content = UIListContentConfiguration.subtitleCell()
            content.text = item.title
            content.textProperties.font = .systemFont(ofSize: 16, weight: .medium)
            content.secondaryText = item.subtitle
            content.secondaryTextProperties.font = .systemFont(ofSize: 13, weight: .regular)
            content.secondaryTextProperties.color = .secondaryLabel
            content.textToSecondaryTextVerticalPadding = 2
            content.image = Self.makeSettingsIcon(systemName: item.iconName, backgroundColor: item.iconColor)
            cell.contentConfiguration = content
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
            return cell
        } else {
            let cell = tableView.dequeueReusableCell(withIdentifier: "ResultCell", for: indexPath)
            var content = cell.defaultContentConfiguration()
            content.text = resultText
            content.textProperties.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
            content.textProperties.color = .secondaryLabel
            content.textProperties.numberOfLines = 0
            cell.contentConfiguration = content
            cell.accessoryType = .none
            cell.selectionStyle = .none
            return cell
        }
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch indexPath.section {
        case 0:
            usageItems[indexPath.row].action()
        case 1:
            showcaseItems[indexPath.row].action()
        default:
            break
        }
    }

    // MARK: - Helpers

    private func L10n(_ key: String) -> String {
        NSLocalizedString(key, comment: "")
    }

    private func updateResultText(_ text: String) {
        resultText = text
        if tableView.window != nil {
            tableView.reloadData()
        } else {
            needsReloadResult = true
        }
    }

    private func showResult(_ result: CGScanResult, prefix: String) {
        let lines = result.decodedCodes.enumerated().map { idx, code in
            "[\(idx + 1)] (\(code.symbologyName)) \(code.text ?? "")"
        }
        let body = lines.isEmpty ? L10n("demo.status.no_code") : lines.joined(separator: "\n")
        let header = String(format: L10n("demo.result_header_fmt"), prefix, result.elapsedMs)
        updateResultText("\(header)\n\n\(body)")
    }

    private static func makeSettingsIcon(systemName: String, backgroundColor: UIColor) -> UIImage {
        let size = CGSize(width: 29, height: 29)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let rect = CGRect(origin: .zero, size: size)
            backgroundColor.setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: 7).fill()

            let symConfig = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
            if let symbol = UIImage(systemName: systemName, withConfiguration: symConfig)?
                .withTintColor(.white, renderingMode: .alwaysOriginal) {
                let symSize = symbol.size
                let origin = CGPoint(x: (size.width - symSize.width) / 2, y: (size.height - symSize.height) / 2)
                symbol.draw(in: CGRect(origin: origin, size: symSize))
            }
        }
    }

    // MARK: - Demo Actions

    private func handleDefaultScanner() {
        Task {
            do {
                let result = try await CGScanner.shared.presentScanner(from: self)
                showResult(result, prefix: L10n("demo.prefix.default_ui"))
            } catch let error as CGScanError where error.code == .cancelled {
                updateResultText(L10n("demo.status.cancelled"))
            } catch {
                updateResultText(String(format: L10n("demo.status.error_fmt"), error.localizedDescription))
            }
        }
    }

    private func handleDebugDemo() {
        let uiConfig = CGScanUIConfig.defaultConfig()
        uiConfig.showsDebugOverlay = true
        uiConfig.showsScanLineAnimation = false
        uiConfig.showsPhotoLibraryButton = false
        uiConfig.showsTorchButton = true
        uiConfig.navigationBarTitle = ""
        uiConfig.scanTips = ""

        let options = CGScanOptions.defaultOptions()
        options.enableContinuousScanning = true

        let vc = CGScannerViewController(uiConfig: uiConfig, options: options)
        vc.modalPresentationStyle = .fullScreen
        present(vc, animated: true)
    }

    private func handleCustomUIScanner() {
        let vc = CustomUIScannerViewController()
        vc.onFinish = { [weak self] result in
            guard let self else { return }
            self.showResult(result, prefix: self.L10n("demo.prefix.custom_ui"))
        }
        vc.onCancel = { [weak self] in
            guard let self else { return }
            self.updateResultText(self.L10n("demo.status.cancelled"))
        }
        navigationController?.pushViewController(vc, animated: true)
    }

    private func handleCameraStream() {
        let vc = CustomCameraStreamViewController()
        vc.onDetected = { [weak self] result in
            guard let self else { return }
            self.showResult(result, prefix: self.L10n("demo.prefix.stream"))
        }
        navigationController?.pushViewController(vc, animated: true)
    }

    private func handlePickPhoto() {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.selectionLimit = 1
        config.filter = .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }
}

extension HomeViewController: PHPickerViewControllerDelegate {

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { [weak self] in
            guard let self else { return }
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self) else { return }
            provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
                DispatchQueue.main.async {
                    guard let self, let image = object as? UIImage else { return }
                    let confirmVC = CGScanPhotoConfirmViewController(image: image)
                    confirmVC.onResult = { [weak self] result, error in
                        guard let self else { return }
                        if let result {
                            self.showResult(result, prefix: self.L10n("demo.prefix.photo"))
                        } else if let nsError = error as NSError?, nsError.code == CGScanErrorCode.cancelled.rawValue {
                            self.updateResultText(self.L10n("demo.status.cancelled"))
                        } else if let error {
                            self.updateResultText(String(format: self.L10n("demo.status.photo_error_fmt"), error.localizedDescription))
                        }
                    }
                    if let nav = self.navigationController {
                        nav.pushViewController(confirmVC, animated: true)
                    } else {
                        confirmVC.modalPresentationStyle = .fullScreen
                        self.present(confirmVC, animated: true)
                    }
                }
            }
        }
    }
}

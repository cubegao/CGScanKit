//
//  CGScannerViewController.swift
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

import AVFoundation
import PhotosUI
import UIKit

@objc public protocol CGScannerViewControllerDelegate: AnyObject {
    /// Invoked when a scan result is confirmed (single code or user-selected from multi-code UI).
    @objc(scannerViewController:didFinishWithResult:)
    func scannerViewController(_ controller: CGScannerViewController, didFinishWith result: CGScanResult)
    /// Invoked whenever deduplicated codes are detected while `CGScanOptions.enableContinuousScanning` is enabled.
    @objc(scannerViewController:didDetectContinuousResult:)
    optional func scannerViewController(_ controller: CGScannerViewController, didDetectContinuousResult result: CGScanResult)
    /// Invoked when the user taps the back/close button.
    @objc optional func scannerViewControllerDidCancel(_ controller: CGScannerViewController)
    /// Invoked when camera permission or hardware setup fails.
    @objc optional func scannerViewController(_ controller: CGScannerViewController, didFailWithError error: Error)
}

/// Ready-to-use, customizable scanner view controller (supports modal presentation, navigation push, and Child VC embedding).
@objcMembers
public final class CGScannerViewController: UIViewController {

    public weak var delegate: CGScannerViewControllerDelegate?
    /// Closure callback alternative to `delegate`.
    public var onResult: CGScanCompletion?
    /// Closure callback invoked for each deduplicated batch when `CGScanOptions.enableContinuousScanning` is enabled.
    public var onContinuousResult: ((CGScanResult) -> Void)?

    /// Optional host-supplied overlay view inserted above camera preview and below multi-code selection overlay.
    public var customOverlayView: UIView? {
        didSet {
            oldValue?.removeFromSuperview()
            if isViewLoaded, let custom = customOverlayView {
                attachCustomOverlay(custom)
            }
        }
    }

    private let uiConfig: CGScanUIConfig
    private let options: CGScanOptions
    private let session: CGScanSession
    private lazy var eventProxy = ScannerEventProxy(owner: self)

    private let previewContainer = UIView()
    private let debugOverlay = ScanDebugOverlayView()
    private lazy var scanOverlay = ScanOverlayView(uiConfig: uiConfig)
    private lazy var multiOverlay = CGScanResultOverlayView(accentColor: uiConfig.accentColor)

    private var hasStarted = false
    private var isCompleted = false
    private var isLowLight = false
    private var scanStartTime: CFTimeInterval = 0
    private var previousSystemNavBarHidden: Bool?
    private let singleImpactGenerator = UIImpactFeedbackGenerator(style: .medium)
    internal var managedByFacade = false

    public var isTorchAvailable: Bool { session.isTorchAvailable }
    public var isTorchOn: Bool { session.isTorchOn }
    /// Current camera zoom factor relative to the lens base zoom (`1.0x` for the main wide camera).
    public var currentZoomFactor: CGFloat { session.currentZoomFactor }

    public override var prefersStatusBarHidden: Bool { uiConfig.isStatusBarHidden }
    public override var preferredStatusBarStyle: UIStatusBarStyle { uiConfig.statusBarStyle }

    @objc(initWithUIConfig:options:)
    public init(uiConfig: CGScanUIConfig? = nil, options: CGScanOptions? = nil) {
        self.uiConfig = (uiConfig?.copy() as? CGScanUIConfig) ?? .defaultConfig()
        self.options = (options?.copy() as? CGScanOptions) ?? .defaultOptions()
        self.session = CGScanSession(options: self.options)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported. Use init(uiConfig:options:).")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        session.stop()
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupLayout()
        bindCallbacks()
        observeLifecycle()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if !uiConfig.isNavigationBarHidden, let nav = navigationController {
            if previousSystemNavBarHidden == nil {
                previousSystemNavBarHidden = nav.isNavigationBarHidden
            }
            nav.setNavigationBarHidden(true, animated: animated)
        }
        if !hasStarted {
            requestCameraAccessAndStart()
        } else if !isCompleted && multiOverlay.isHidden {
            session.resume()
            scanOverlay.startScanLineAnimation()
        }
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let wasHidden = previousSystemNavBarHidden {
            navigationController?.setNavigationBarHidden(wasHidden, animated: animated)
        }
        session.stop()
        scanOverlay.stopScanLineAnimation()
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        session.previewLayer.frame = previewContainer.bounds
    }

    // MARK: - Public Controls

    public func pauseScanning() {
        session.stop()
        scanOverlay.stopScanLineAnimation()
    }

    public func resumeScanning() {
        isCompleted = false
        isLowLight = false
        multiOverlay.dismiss()
        scanOverlay.isHidden = false
        scanOverlay.setTorchState(isOn: session.isTorchOn, isLowLight: false)
        scanOverlay.startScanLineAnimation()
        scanStartTime = CACurrentMediaTime()
        if uiConfig.enableHapticFeedback {
            singleImpactGenerator.prepare()
        }
        session.resume()
    }

    public func setTorchEnabled(_ enabled: Bool) {
        session.setTorchEnabled(enabled)
        scanOverlay.setTorchState(isOn: enabled, isLowLight: isLowLight)
    }

    /// Sets the camera zoom factor relative to the lens base zoom (`1.0x` = default wide angle).
    public func setZoomFactor(_ factor: CGFloat, animated: Bool = true) {
        session.setZoomFactor(factor, animated: animated)
    }

    public func presentPhotoPicker() {
        pauseScanning()
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.selectionLimit = 1
        config.filter = .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = eventProxy
        present(picker, animated: true)
    }

    // MARK: - Setup

    private func setupLayout() {
        previewContainer.backgroundColor = .black
        previewContainer.frame = view.bounds
        previewContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(previewContainer)

        session.previewLayer.frame = previewContainer.bounds
        previewContainer.layer.addSublayer(session.previewLayer)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTapToFocus(_:)))
        previewContainer.addGestureRecognizer(tap)

        if options.enableDoubleTapToZoom {
            let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTapToZoom(_:)))
            doubleTap.numberOfTapsRequired = 2
            previewContainer.addGestureRecognizer(doubleTap)
            tap.require(toFail: doubleTap)
        }

        if options.enablePinchToZoom {
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinchToZoom(_:)))
            previewContainer.addGestureRecognizer(pinch)
        }

        debugOverlay.frame = view.bounds
        debugOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        debugOverlay.isHidden = !uiConfig.showsDebugOverlay
        view.addSubview(debugOverlay)

        scanOverlay.frame = view.bounds
        scanOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(scanOverlay)

        multiOverlay.frame = view.bounds
        multiOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(multiOverlay)

        if let custom = customOverlayView {
            attachCustomOverlay(custom)
        }
    }

    private func attachCustomOverlay(_ custom: UIView) {
        view.insertSubview(custom, belowSubview: multiOverlay)
        if custom.translatesAutoresizingMaskIntoConstraints {
            custom.frame = view.bounds
            custom.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        } else {
            NSLayoutConstraint.activate([
                custom.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                custom.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                custom.topAnchor.constraint(equalTo: view.topAnchor),
                custom.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])
        }
    }

    private func bindCallbacks() {
        session.delegate = eventProxy
        session.onSingleCodeWithFrozenFrame = { [weak self] code, frozenImage in
            self?.presentSingleCodeConfirmation(code: code, frozenImage: frozenImage)
        }

        scanOverlay.onClose = { [weak self] in
            self?.handleCancel()
        }
        scanOverlay.onToggleTorch = { [weak self] in
            guard let self else { return }
            let enabled = self.session.toggleTorch()
            self.scanOverlay.setTorchState(isOn: enabled, isLowLight: self.isLowLight)
        }
        scanOverlay.onPickPhoto = { [weak self] in
            self?.presentPhotoPicker()
        }

        multiOverlay.onSelect = { [weak self] code in
            guard let self else { return }
            let elapsedMs = max(0, (CACurrentMediaTime() - self.scanStartTime) * 1000.0)
            let result = CGScanResult(codes: [code], elapsedMs: elapsedMs)
            self.deliverSuccess(result)
        }
        multiOverlay.onResume = { [weak self] in
            self?.resumeFromMultiCodeCancel()
        }
    }

    private func resumeFromMultiCodeCancel() {
        isCompleted = false
        isLowLight = false
        multiOverlay.dismiss()
        scanOverlay.isHidden = false
        scanOverlay.setTorchState(isOn: session.isTorchOn, isLowLight: false)
        scanOverlay.startScanLineAnimation()
        scanStartTime = CACurrentMediaTime()
        session.resumeFromMultiCodeCancel()
    }

    private func observeLifecycle() {
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(appWillResignActive),
                                               name: UIApplication.willResignActiveNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(appDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification,
                                               object: nil)
    }

    // MARK: - Camera Permissions

    private func requestCameraAccessAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.startSession()
                    } else {
                        self.handlePermissionDenied()
                    }
                }
            }
        default:
            handlePermissionDenied()
        }
    }

    private func startSession() {
        guard !hasStarted else { return }
        hasStarted = true
        scanStartTime = CACurrentMediaTime()
        if uiConfig.enableHapticFeedback {
            singleImpactGenerator.prepare()
        }
        session.start()
        scanOverlay.startScanLineAnimation()
    }

    private func handlePermissionDenied() {
        let alert = UIAlertController(title: CGScanL10n.cameraPermissionTitle,
                                      message: CGScanL10n.cameraPermissionMessage,
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: CGScanL10n.cancel, style: .cancel) { [weak self] _ in
            self?.deliverError(CGScanError.cameraPermissionDenied())
        })
        alert.addAction(UIAlertAction(title: CGScanL10n.settings, style: .default) { _ in
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        })
        present(alert, animated: true)
    }

    // MARK: - Result Delivery

    private func presentSingleCodeConfirmation(code: CGScanCode, frozenImage: UIImage?) {
        guard !isCompleted else { return }
        let elapsedMs = max(0, (CACurrentMediaTime() - scanStartTime) * 1000.0)
        if uiConfig.enableHapticFeedback {
            singleImpactGenerator.impactOccurred()
        }
        debugOverlay.update(markers: [])
        scanOverlay.stopScanLineAnimation()
        scanOverlay.isHidden = true

        multiOverlay.presentSingleConfirmation(image: frozenImage,
                                               code: code,
                                               contentMode: .scaleAspectFill) { [weak self] in
            guard let self else { return }
            self.deliverSuccess(CGScanResult(codes: [code], elapsedMs: elapsedMs), triggerHaptic: false)
        }
    }

    private func deliverSuccess(_ result: CGScanResult, triggerHaptic: Bool = true) {
        guard !isCompleted else { return }
        isCompleted = true
        if triggerHaptic && uiConfig.enableHapticFeedback {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        session.stop()
        scanOverlay.stopScanLineAnimation()

        let emit = { [weak self] in
            guard let self else { return }
            self.delegate?.scannerViewController(self, didFinishWith: result)
            self.onResult?(result, nil)
        }

        if managedByFacade {
            closeController(completion: emit)
        } else {
            emit()
        }
    }

    private func handleCancel() {
        guard !isCompleted else { return }
        isCompleted = true
        session.stop()
        scanOverlay.stopScanLineAnimation()

        let emit = { [weak self] in
            guard let self else { return }
            self.delegate?.scannerViewControllerDidCancel?(self)
            self.onResult?(nil, CGScanError.cancelled())
        }

        if managedByFacade || presentingViewController != nil || navigationController != nil {
            closeController(completion: emit)
        } else {
            emit()
        }
    }

    fileprivate func deliverError(_ error: Error) {
        guard !isCompleted else { return }
        isCompleted = true
        session.stop()
        scanOverlay.stopScanLineAnimation()

        let emit = { [weak self] in
            guard let self else { return }
            self.delegate?.scannerViewController?(self, didFailWithError: error)
            self.onResult?(nil, error)
        }

        if managedByFacade {
            closeController(completion: emit)
        } else {
            emit()
        }
    }

    private func closeController(completion: @escaping () -> Void) {
        if let nav = navigationController, nav.viewControllers.first !== self {
            nav.popViewController(animated: true)
            completion()
        } else if presentingViewController != nil {
            dismiss(animated: true, completion: completion)
        } else {
            completion()
        }
    }

    // MARK: - Internal Event Handlers (invoked by ScannerEventProxy)

    fileprivate func handleSessionSingleCode(_ code: CGScanCode) {
        let elapsedMs = max(0, (CACurrentMediaTime() - scanStartTime) * 1000.0)
        deliverSuccess(CGScanResult(codes: [code], elapsedMs: elapsedMs))
    }

    fileprivate func handleSessionMultipleCodes(_ codes: [CGScanCode], frozenImage: UIImage?) {
        if uiConfig.enableHapticFeedback {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        debugOverlay.update(markers: [])
        scanOverlay.stopScanLineAnimation()
        scanOverlay.isHidden = true
        multiOverlay.present(image: frozenImage, codes: codes, contentMode: .scaleAspectFill)
    }

    fileprivate func handleSessionContinuousCodes(_ codes: [CGScanCode], elapsedMs: Double) {
        guard !isCompleted, !codes.isEmpty else { return }
        if uiConfig.enableHapticFeedback {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        let result = CGScanResult(codes: codes, elapsedMs: elapsedMs)
        delegate?.scannerViewController?(self, didDetectContinuousResult: result)
        onContinuousResult?(result)
    }

    fileprivate func handleSessionRealtimeCodes(_ codes: [CGScanCode]) {
        guard uiConfig.showsDebugOverlay else { return }
        let markers = codes.compactMap { code -> CGScanOverlayMarker? in
            let rect = session.viewRect(for: code)
            guard !rect.isNull, rect.width > 0, rect.height > 0 else { return nil }
            let corners = session.viewCorners(for: code)
            return CGScanOverlayMarker(code: code, viewRect: rect, viewCorners: corners)
        }
        debugOverlay.update(markers: markers)
    }

    fileprivate func handleSessionLowLight(_ isLowLight: Bool) {
        self.isLowLight = isLowLight
        scanOverlay.setTorchState(isOn: session.isTorchOn, isLowLight: isLowLight)
    }

    fileprivate func handlePickedImage(_ image: UIImage) {
        let confirmVC = CGScanPhotoConfirmViewController(image: image, uiConfig: uiConfig, options: options)
        confirmVC.modalPresentationStyle = .fullScreen
        confirmVC.onResult = { [weak self] result, _ in
            guard let self else { return }
            if let result {
                self.deliverSuccess(result, triggerHaptic: false)
            } else {
                self.resumeScanning()
            }
        }
        present(confirmVC, animated: true)
    }

    // MARK: - Actions

    @objc private func handleTapToFocus(_ gesture: UITapGestureRecognizer) {
        guard !isCompleted, multiOverlay.isHidden, session.isRunning else { return }
        let point = gesture.location(in: previewContainer)
        session.focus(atPreviewPoint: point)
    }

    @objc private func handleDoubleTapToZoom(_ gesture: UITapGestureRecognizer) {
        guard !isCompleted, multiOverlay.isHidden, session.isRunning else { return }
        session.toggleDoubleTapZoom()
    }

    @objc private func handlePinchToZoom(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            guard !isCompleted, multiOverlay.isHidden, session.isRunning else { return }
            session.beginPinchZoom()
        case .changed:
            guard !isCompleted, multiOverlay.isHidden, session.isRunning else { return }
            session.updatePinchZoom(scale: gesture.scale)
        case .ended, .cancelled, .failed:
            session.endPinchZoom()
        default:
            break
        }
    }

    @objc private func appWillResignActive() {
        session.stop()
        scanOverlay.stopScanLineAnimation()
    }

    @objc private func appDidBecomeActive() {
        guard hasStarted, !isCompleted, multiOverlay.isHidden, presentedViewController == nil else { return }
        session.resume()
        scanOverlay.startScanLineAnimation()
    }
}

// MARK: - Private Delegate Proxy (keeps internal delegate protocols out of public headers)

private final class ScannerEventProxy: NSObject, CGScanSessionDelegate, PHPickerViewControllerDelegate {

    private weak var owner: CGScannerViewController?

    init(owner: CGScannerViewController) {
        self.owner = owner
    }

    func scanSession(_ session: CGScanSession, didDetectSingleCode code: CGScanCode) {
        owner?.handleSessionSingleCode(code)
    }

    func scanSession(_ session: CGScanSession, didDetectMultipleCodes codes: [CGScanCode], frozenImage: UIImage?) {
        owner?.handleSessionMultipleCodes(codes, frozenImage: frozenImage)
    }

    func scanSession(_ session: CGScanSession, didDetectContinuousCodes codes: [CGScanCode], elapsedMs: Double) {
        owner?.handleSessionContinuousCodes(codes, elapsedMs: elapsedMs)
    }

    func scanSession(_ session: CGScanSession, didUpdateRealtimeCodes codes: [CGScanCode]) {
        owner?.handleSessionRealtimeCodes(codes)
    }

    func scanSession(_ session: CGScanSession, didChangeZoomFactor factor: CGFloat, isUserInitiated: Bool) {
    }

    func scanSession(_ session: CGScanSession, didChangeLowLightState isLowLight: Bool) {
        owner?.handleSessionLowLight(isLowLight)
    }

    func scanSession(_ session: CGScanSession, didFailWithError error: Error) {
        owner?.deliverError(error)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { [weak self] in
            guard let owner = self?.owner else { return }
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self) else {
                owner.resumeScanning()
                return
            }

            provider.loadObject(ofClass: UIImage.self) { [weak owner] object, _ in
                DispatchQueue.main.async {
                    guard let owner else { return }
                    guard let image = object as? UIImage else {
                        owner.resumeScanning()
                        return
                    }
                    owner.handlePickedImage(image)
                }
            }
        }
    }
}

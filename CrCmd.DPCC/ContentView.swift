import SwiftUI

struct ContentView: View {
    @StateObject private var vm = CameraViewModel()
    @FocusState private var isTextFieldFocused: Bool
    @State private var isMonitorPresented = false

    let candidates = [
		"D20D (Shutter_Speed)",
		"5007 (F_Number)",
		"5010 (Exposure_Bias_Compensation)",
		"D21E (ISO_Sensitivity)",
		"500E (Exposure_Program_Mode)",
    ]

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 8) {

            GroupBox("Camera - DP,CC") {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 8) {
				        VStack(alignment: .leading) {
		                    HStack {
								Button {
								    (vm.cameraStatus == "connected") ? vm.disconnect(): vm.connect()
								} label: {
								    Text("connect")
								        .foregroundColor(
								        	!vm.canConnect ? .gray :
								        	(vm.cameraStatus == "connected") ? .white : .primary)
								        .frame(width: 80, height: 32)
								        .background(
								            Capsule()
								                .fill((vm.cameraStatus == "connected") ? Color.blue : Color(.systemBackground))
								        )
								}.disabled(!vm.canConnect)

		                        Picker("Connection", selection: $vm.connectionMode) {
		                            ForEach(CameraConnectionMode.allCases) { mode in
		                                Text(mode.rawValue).tag(mode)
		                            }
		                        }
		                        .pickerStyle(.segmented)
		                        .frame(width: 100)
		                        .disabled(vm.cameraStatus == "connected")

		                        if (vm.connectionMode == .ip) && (vm.cameraStatus != "connected") {
		                            TextField("192.168.1.xx", text: $vm.ipAddress)
		                                .textFieldStyle(.roundedBorder)
		                                .keyboardType(.numbersAndPunctuation)
		                                .textInputAutocapitalization(.never)
		                                .autocorrectionDisabled()
		                                .frame(width: 130)
		                                .disabled(vm.cameraStatus == "connected")
		                        }

		                        Text(vm.cameraName + (vm.cameraName == "(none)" ? "": " - " + vm.cameraStatus))
							}

		                    HStack {
		                        Button {
		                            vm.toggleLiveview()
								} label: {
								    Text("LiveView")
								        .foregroundColor(
								        	(vm.cameraStatus != "connected") ? .gray :
								        	vm.isLiveview ? .white : .primary)
								        .frame(width: 80, height: 32)
								        .background(
								            Capsule()
								                .fill((vm.cameraStatus == "connected" && vm.isLiveview) ? Color.blue : Color(.systemBackground))
								        )
		                        }

		                        Button("listCC") {
		                            vm.listcc()
		                        }
		                        
		                        Button("setup") {
		                            vm.setupCamera()
		                        }

		                        Button("capture") {
		                            vm.capture()
		                        }
		                    }.disabled(vm.cameraStatus != "connected" || vm.isPhotoBusy)
						} // VStack
						if vm.cameraStatus != "connected" {
							Button("Visit SohtaMei") {
								if let url = URL(string: "http://sohta02.web.fc2.com/camera_crCmdDPCC.html") {
								    UIApplication.shared.open(url)
								}
							}
						} else {
                            Button {
                                isTextFieldFocused = false
                                isMonitorPresented = true
                            } label: {
                                Label("Full screen", systemImage: "arrow.up.left.and.arrow.down.right")
                            }
                            .disabled(!vm.isLiveview || vm.previewImage == nil)
						}
                    }

                    if vm.cameraStatus == "connected" && vm.isLiveview {
                        Button {
                            isTextFieldFocused = false
                            isMonitorPresented = true
                        } label: {
                            LiveViewImage(image: vm.previewImage)
                                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                                .overlay(alignment: .bottomTrailing) {
                                    Label("Full screen", systemImage: "arrow.up.left.and.arrow.down.right")
                                        .font(.caption)
                                        .padding(8)
                                        .background(.black.opacity(0.65), in: Capsule())
                                        .padding(8)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open full-screen live view")
                    }

                    Divider()
                    FilterControls(viewModel: vm)
                    Divider()

                    HStack(alignment: .top) {
                    	HStack {
	                        Text("code 0x")
				            TextField("0000", text: $vm.codeHex)
				                .textFieldStyle(.roundedBorder)
                                .keyboardType(.numbersAndPunctuation)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
				                .focused($isTextFieldFocused)
				                .frame(width: 80)
					            .onSubmit {
			                    	vm.updateDPCC()
					            }
					            .onChange(of: isTextFieldFocused) { _, focused in
					                if !focused {
					                    if vm.cameraStatus == "connected" {
					                    	vm.updateDPCC()
					                    }
					                }
					            }
				        	if !isTextFieldFocused {
				            	Text(vm.describingDPCC(vm.codeHex))
		            		}
						}

			            if isTextFieldFocused {
			                VStack(spacing: 0) {
			                    ForEach(candidates, id: \.self) { item in
			                        Button {
			                            vm.codeHex = item.components(separatedBy: " ").first ?? item
			                            isTextFieldFocused = false
			                        } label: {
			                            HStack {
			                                Text(item)
			                                    .foregroundColor(.primary)
			                                Spacer()
			                            }
			                            .padding(.horizontal, 12)
			                            .padding(.vertical, 10)
			                            .background(Color.white)
			                        }
			                        .buttonStyle(.plain)

			                        Divider()
			                    }
			                }
			            }
                    }

                    HStack {
						TextField("", text: $vm.dpParams, axis: .vertical)
			                .textFieldStyle(.roundedBorder)
						    .lineLimit(5...20)
					}
					if (vm.cameraStatus == "connected") && (vm.modeInput != .Disabled) {
	                    HStack {
							if vm.modeInput == .DP {
			                    Button("min") { vm.setDP(.Min) }
			                    Button("dec") { vm.setDP(.Dec) }
			                    Button("inc") { vm.setDP(.Inc) }
			                    Button("max") { vm.setDP(.Max) }
							} else {
						        Button("set(2->1)") { vm.setCC(2, 1) }
			                    Button("set(2)") { vm.setCC(2) }
			                    Button("set(1)") { vm.setCC(1) }
							}
	                        Text(" ")

	                        TextField("0000", text: $vm.dpSetVal)
				                .textFieldStyle(.roundedBorder)
                                .keyboardType(.numbersAndPunctuation)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
				                .frame(width: 100)
				                .onSubmit {
				                	vm.setDPCC()
				            	}
		                    Button("set") { vm.setDPCC() }
						}
                    }
                } // VStack
            } // GroupBox

            GroupBox("Log") {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(vm.logText)
                                .font(.system(.footnote, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .topLeading)

                            Color.clear
                                .frame(height: 1)
                                .id("BOTTOM")
                        }
                    }
                    .onChange(of: vm.logText) {
                        withAnimation {
                            proxy.scrollTo("BOTTOM", anchor: .bottom)
                        }
                    }
                }
            }
            .frame(height: 180)
        } // VStack
        .padding()
        } // ScrollView
        .fullScreenCover(isPresented: $isMonitorPresented) {
            LiveViewMonitor(viewModel: vm)
        }
    } // body
}

#Preview {
    ContentView()
}

platform :ios, '15.0'
inhibit_all_warnings!

target 'SparkCamera' do
  use_frameworks!
  pod 'SnapKit', '~> 5.0'
  pod 'SwiftMessages'
  pod 'RealmSwift', '~> 10.45.0'

  target 'SparkCameraTests' do
    inherit! :search_paths
  end
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
      config.build_settings['CODE_SIGNING_ALLOWED'] = 'NO'
      config.build_settings['CODE_SIGNING_REQUIRED'] = 'NO'
    end
  end
end

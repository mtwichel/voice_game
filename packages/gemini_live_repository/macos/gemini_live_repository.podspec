#
# Run `pod lib lint` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'gemini_live_repository'
  s.version          = '0.1.0'
  s.summary          = 'macOS audio route helpers for gemini_live_repository.'
  s.description      = <<-DESC
macOS plugin for classifying default audio output (headphones vs speakers).
                       DESC
  s.homepage         = 'https://github.com/example/voice_game'
  s.license          = { :type => 'BSD', :file => '../LICENSE' }
  s.author           = { 'VGV' => 'dev@example.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'FlutterMacOS'
  s.platform = :osx, '10.15'
end

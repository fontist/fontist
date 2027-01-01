# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe Fontist::Discovery do
  def env(overrides = {})
    {
      os: "unix",
      root: "/fontist-env-root",
      home: "/home/u",
      fontconfig_file: "/nonexistent/fonts.conf",
      xdg_config_home: "/nonexistent/config",
    }.merge(overrides)
  end

  describe ".font_dirs" do
    it "lists the unix platform folders in order without duplicates" do
      dirs = described_class.font_dirs(env)
      expect(dirs).to eq([
        "/fontist-env-root/usr/share/fonts",
        "/fontist-env-root/usr/local/share/fonts",
        "/fontist-env-root/run/host/fonts",
        "/fontist-env-root/run/host/local-fonts",
        "/fontist-env-root/run/host/user-fonts",
        "/home/u/.local/share/fonts",
        "/home/u/.fonts",
      ])
    end

    it "adds XDG data dirs and data home" do
      dirs = described_class.font_dirs(
        env(xdg_data_home: "/data/u", xdg_data_dirs: "/opt/share:/usr/local/share"),
      )
      expect(dirs).to include("/data/u/fonts", "/fontist-env-root/opt/share/fonts")
    end

    it "lists the macOS folders and Apple font asset folders" do
      Dir.mktmpdir do |root|
        asset = File.join(root, "System", "Library", "AssetsV2",
                          "com_apple_MobileAsset_Font7")
        FileUtils.mkdir_p(asset)
        FileUtils.mkdir_p(File.join(root, "System", "Library", "AssetsV2",
                                    "other"))
        dirs = described_class.font_dirs(env(os: "macos", root: root))
        expect(dirs).to include(
          "#{root}/System/Library/Fonts",
          "#{root}/Library/Fonts",
          "#{root}/Network/Library/Fonts",
          "/home/u/Library/Fonts",
          asset,
        )
        expect(dirs).not_to include(File.join(root, "System", "Library",
                                              "AssetsV2", "other"))
      end
    end

    it "lists the Windows folders and the user font folder" do
      dirs = described_class.font_dirs(
        env(os: "windows", windir: "C:/Windows",
            local_app_data: "C:/Users/u/AppData/Local"),
      )
      expect(dirs).to eq([
        "C:/Windows/Fonts",
        "C:/Users/u/AppData/Local/Microsoft/Windows/Fonts",
      ])
    end

    it "lists the Haiku folders" do
      dirs = described_class.font_dirs(env(os: "haiku"))
      expect(dirs).to eq([
        "/fontist-env-root/boot/system/data/fonts",
        "/fontist-env-root/boot/system/non-packaged/data/fonts",
        "/home/u/config/data/fonts",
        "/home/u/config/non-packaged/data/fonts",
      ])
    end

    it "lists nothing on platforms without font folders" do
      expect(described_class.font_dirs(env(os: "none"))).to eq([])
    end

    it "reads fontconfig dir/remap-dir/include entries under the env root" do
      Dir.mktmpdir do |root|
        conf_dir = File.join(root, "etc", "fonts")
        FileUtils.mkdir_p(File.join(conf_dir, "conf.d"))
        File.write(File.join(conf_dir, "fonts.conf"), <<~XML)
          <?xml version="1.0"?>
          <fontconfig>
            <!-- <dir>/commented/out</dir> -->
            <dir>/custom/fonts</dir>
            <remap-dir as-path="/custom/fonts">/remapped/fonts</remap-dir>
            <dir prefix="relative">rel/fonts</dir>
            <dir prefix="xdg">fonts</dir>
            <dir>~/homefonts</dir>
            <include ignore_missing="yes">conf.d</include>
          </fontconfig>
        XML
        File.write(File.join(conf_dir, "conf.d", "10-extra.conf"),
                   "<fontconfig><dir>/extra/fonts</dir></fontconfig>")
        File.write(File.join(conf_dir, "conf.d", "README.txt"),
                   "<fontconfig><dir>/ignored</dir></fontconfig>")

        dirs = described_class.font_dirs(
          env(root: root, fontconfig_file: nil,
              xdg_config_home: File.join(root, "no-config"),
              xdg_data_home: File.join(root, "data")),
        )
        expect(dirs).to include(
          "#{root}/custom/fonts",
          "#{root}/remapped/fonts",
          "#{root}/etc/fonts/rel/fonts",
          "#{root}/data/fonts",
          "/home/u/homefonts",
          "#{root}/extra/fonts",
        )
        expect(dirs).not_to include("/commented/out", "#{root}/ignored")
      end
    end

    it "reads the user's fontconfig configuration" do
      Dir.mktmpdir do |root|
        FileUtils.mkdir_p(File.join(root, "config", "fontconfig", "conf.d"))
        File.write(File.join(root, "config", "fontconfig", "fonts.conf"),
                   "<fontconfig><dir>/user/fonts</dir></fontconfig>")
        File.write(File.join(root, "config", "fontconfig", "conf.d",
                             "50-user.conf"),
                   "<fontconfig><dir>/user-extra</dir></fontconfig>")
        dirs = described_class.font_dirs(
          env(root: root, fontconfig_file: nil,
              xdg_config_home: File.join(root, "config")),
        )
        expect(dirs).to include("#{root}/user/fonts", "#{root}/user-extra")
      end
    end

    it "reads the host configuration inside a Flatpak sandbox" do
      Dir.mktmpdir do |root|
        FileUtils.mkdir_p(File.join(root, "run", "host", "etc", "fonts"))
        File.write(File.join(root, "run", "host", "etc", "fonts", "fonts.conf"),
                   "<fontconfig><dir>/hostonly/fonts</dir></fontconfig>")
        dirs = described_class.font_dirs(env(root: root, flatpak: true))
        expect(dirs).to include("#{root}/run/host/hostonly/fonts")
      end
    end

    it "accepts string-keyed env hashes" do
      dirs = described_class.font_dirs(
        "os" => "windows", "windir" => "C:/Windows",
        "local_app_data" => "C:/Users/u/AppData/Local"
      )
      expect(dirs.first).to eq("C:/Windows/Fonts")
    end
  end

  describe ".office_font_dirs" do
    it "lists Office's cloud and application font folders on macOS" do
      dirs = described_class.office_font_dirs(env(os: "macos"))
      expect(dirs).to include(
        "/home/u/Library/Group Containers/UBF8T346G9.Office/FontCache/4/CloudFonts",
        "/fontist-env-root/Applications/Microsoft Word.app/Contents/Resources/DFonts",
      )
    end

    it "lists Office's cloud font folder on Windows" do
      dirs = described_class.office_font_dirs(
        env(os: "windows", local_app_data: "C:/Users/u/AppData/Local"),
      )
      expect(dirs).to eq(["C:/Users/u/AppData/Local/Microsoft/FontCache/4/CloudFonts"])
    end

    it "lists nothing on Linux" do
      expect(described_class.office_font_dirs(env)).to eq([])
    end
  end

  describe "generic and metric tables" do
    it "lists metric-compatible candidates" do
      expect(described_class.metric_family_candidates("Calibri")).to eq(["Carlito"])
      expect(described_class.metric_family_candidates(" ariaL ")).to eq(["Liberation Sans"])
      expect(described_class.metric_family_candidates("No Such Font")).to eq([])
    end

    it "lists substitute candidates from the DesignCraft table" do
      expect(described_class.substitute_candidates("Calibri Light"))
        .to eq(["Carlito", "Liberation Sans"])
      expect(described_class.substitute_candidates("Myriad Pro"))
        .to eq(["Source Sans 3", "Source Sans Pro", "Liberation Sans"])
      expect(described_class.substitute_candidates("No Such Font")).to eq([])
    end

    it "tries the service, platform, then other platforms' generic lists" do
      candidates = described_class.generic_candidates(
        "sans-serif", "unix", ["Configured Sans"], [],
      )
      expect(candidates.first(3)).to eq(["Configured Sans", "DejaVu Sans", "Noto Sans"])
      expect(candidates).to include("Arial", "Helvetica")

      ui = described_class.generic_candidates("system-ui", "windows", [],
                                              ["Configured Sans"])
      expect(ui.first(4)).to eq(["Segoe UI", "Tahoma", "Configured Sans", "Arial"])
    end
  end
end

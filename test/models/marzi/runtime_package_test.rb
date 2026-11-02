require "test_helper"

# MARZI.md records where the vendored runtime came from. These tests keep that
# record true: a new pin or an edited file must also change the record.
class Marzi::RuntimePackageTest < ActiveSupport::TestCase
  RUNTIME = Rails.root.join("vendor/javascript/@darzi--core.js")

  test "the vendored runtime has the checksum that MARZI.md records" do
    assert Rails.root.join("MARZI.md").read.include?(Digest::SHA256.file(RUNTIME).hexdigest), "MARZI.md must record this file's checksum"
  end

  test "the vendored runtime is one file that loads nothing else" do
    source = RUNTIME.readlines.drop(1).join # the first line names the download's source

    assert_no_match(/^\s*import\b|\bimport\s*\(|\bimport\.meta\b|\bfrom\s*["'`]|\brequire\s*\(|https?:/, source)
  end

  test "the vendored templates have the checksums that MARZI.md records" do
    record = Rails.root.join("MARZI.md").read

    Marzi::Prompt::TEMPLATES.each do |name|
      checksum = Digest::SHA256.file(Rails.root.join("vendor/marzi/prompts/#{name}.md")).hexdigest
      assert record.include?(checksum), "MARZI.md must record the checksum of #{name}"
    end
  end

  test "the app finds all three vendored templates and can fill them" do
    assert Marzi::Prompt.available?

    Marzi::Prompt::TEMPLATES.each do |name|
      text = Marzi::Prompt.render(name, capabilities: "C", libraries: "L", request: "R", previous: "P", fault: "F")
      assert text.start_with?("You are"), name
      assert_includes text, "darzi.call", name
    end
  end

  test "the test fixtures are the vendored templates, byte for byte" do
    Marzi::Prompt::TEMPLATES.each do |name|
      vendored = Rails.root.join("vendor/marzi/prompts/#{name}.md").binread
      assert_equal vendored, file_fixture("marzi_prompts/#{name}.md").binread, name
    end
  end
end

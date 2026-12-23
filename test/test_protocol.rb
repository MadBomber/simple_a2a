# frozen_string_literal: true

require "test_helper"

class TestProtocol < Minitest::Test
  P = A2A::Protocol

  def test_negotiate
    { "1.0" => "1.0", " 1.0.1 " => "1.0", "0.3" => "0.3", "0.3.0" => "0.3", "" => "0.3", nil => "0.3" }
      .each { |requested, version| assert_equal version, P.negotiate(requested) }
    ["0.2", "1", "2.0", "x"].each do |requested|
      assert_raises(A2A::VersionNotSupportedError) { P.negotiate(requested) }
    end
  end


  def test_timestamp_is_utc_with_milliseconds
    assert_equal "2026-01-01T06:00:00.250Z", P.timestamp(Time.new(2026, 1, 1, 0, 0, 0.25, "-06:00"))
  end
end

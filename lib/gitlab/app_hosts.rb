# frozen_string_literal: true

module Gitlab
  # The groups which have applications of their own: Caddy reads this list (volume apphosts) to serve
  # *.<group>.apps.k3s.<domain> with a certificate. A group is added when an environment of one of its projects is
  # provisioned, and when a Zulip organization is hosted.
  module AppHosts
    DIRECTORY = '/pod/apphosts'

    def self.add(name)
      return unless File.directory?(DIRECTORY)

      File.open(File.join(DIRECTORY, 'groups'), File::RDWR | File::CREAT, 0o644) do |file|
        file.flock(File::LOCK_EX)
        names = file.read.split
        next if names.include?(name)

        file.rewind
        file.write("#{(names + [name]).join("\n")}\n")
        file.flush
      end
    end
  end
end

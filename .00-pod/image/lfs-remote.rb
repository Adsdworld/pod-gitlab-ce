# frozen_string_literal: true

# The files of Git LFS which GitLab wrote on its own disk are now served by the storage of LFS_S3_ENDPOINT, from the
# same folder (docker-compose.lfs.yml). Each one is looked for there, and only those found with the right size are
# recorded as remote. Nothing is copied nor deleted; it can be run again.
store = LfsObjectUploader.object_store_options
abort 'LFS_S3_ENDPOINT is not set' unless store.enabled

connection = Fog::Storage.new(LfsObjectUploader.object_store_credentials)
moved = 0
missing = []
LfsObject.where(file_store: [nil, ObjectStorage::Store::LOCAL]).find_each do |object|
  key = File.join(object.oid[0, 2], object.oid[2, 2], object.oid[4..])
  size = begin
    connection.head_object(store.remote_directory, key).headers['Content-Length'].to_i
  rescue Excon::Error::NotFound
    nil
  end
  next missing << "#{object.oid} (#{size ? "#{size} bytes instead of #{object.size}" : 'not found'})" if size != object.size

  object.update_column(:file_store, ObjectStorage::Store::REMOTE)
  moved += 1
end
puts "lfs: #{moved} files are read from #{store.remote_directory}, #{missing.size} left as they were"
puts missing.first(20)
exit 1 if missing.any?

[Documentation](REFERENCE.md) / Application services

# File storage

## Stream files on named disks

Generated apps include [turlo-storage](../packages/storage/src/turlo_storage/Files.terl)
in the framework snapshot. Add this entry under `[dependencies]` in
`terlan.toml` to use it.

```toml
turlo-storage = { path = "vendor/turlo/packages/storage" }
```

Choose an application-owned root, a maximum object size and a chunk size
in bytes. Keep the root private and free of symbolic links. Opening a volume
checks the existing tree. Only trusted application code should modify it.

```terlan
when { Ok(reports) <- Files.local("reports", root, 10485760, 65536) }
else { Err(reason) -> Err(reason) };
reports.put("weekly/report.csv", content).
```

`put` accepts a `Bytes` buffer. Use `upload(key, source)` for a producer
implementing `ChunkSource`. Return `Some(bytes)` at the requested offset
within the supplied limit and `None` at EOF. Use `download(key, sink)` with
a `ChunkSink` to receive each offset and its binary data. A failed sink
stops the transfer immediately. Streaming happens between the storage
provider and these application callbacks. Terlan's HTTP `Response.file`
currently buffers a whole file.

Select configured volumes with `Disks(reports, photos).disk("reports")`.
Keys are relative, slash-separated names. Each segment starts with an
ASCII letter, digit, underscore or hyphen and may contain subsequent dots.
Limit each segment to 128 bytes and the key to 1024 bytes. Absolute paths,
backslashes, encoded separators and dot segments are rejected.

| Operation | Behavior |
| --- | --- |
| `make_directory(key)` | Create missing directories. Uploads also create their parents. |
| `entries(key)` | List immediate children as sorted disk-relative keys. Use an empty string at the root. |
| `metadata(key)` | Return byte size, chunk count, version and modification time in Unix nanoseconds. |
| `delete(key)` | Remove the manifest and its data chunks. |
| `remove_directory(key)` | Remove an empty directory below the volume root. |

Serialize conflicting operations on a key or directory. Each upload writes
a new generation of chunks before publishing the manifest. A producer error
leaves the previous object readable. A process crash or disk failure during
manifest publication can leave a damaged manifest or orphaned chunks.

### Temporary download permissions

Bind a server secret of at least 32 random bytes with `disk.downloads(secret)`.
Use the resulting handle's `temporary_url(key, expiry)` to issue a relative
GET URL expiring at a Unix second. Serve `/files/<disk-name>` on the intended
origin and pass the original request to `links.download(request, sink)`.
The signed permission covers the disk, key, version and deadline. Replacing
or deleting the object revokes the previous URL. Treat the URL as a bearer
credential and authorize the caller before issuing it.

`Files.isolated(name, maximum, chunk)` creates a test fixture. Use its
`volume` and call `close()` to remove the generated directory.
Run `make test-files test-files-new` for the [transfer and access checks](../examples/providers/scripts/CheckFiles.terls)
in the providers example and a fresh PostgreSQL app.

---

Previous · [Caching and feature flags](cache.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Mail and notifications](notifications.md)

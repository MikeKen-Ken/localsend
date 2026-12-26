use sha2::{Digest, Sha256};
use std::ffi::c_void;
use std::slice;

/// Incrementally updates an IEEE 802.3 CRC-32 digest using hardware-accelerated `crc32fast`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pulsedrop_crc32_update(crc: u32, ptr: *const u8, len: usize) -> u32 {
    if ptr.is_null() || len == 0 {
        return crc;
    }
    let data = unsafe { slice::from_raw_parts(ptr, len) };
    let mut hasher = crc32fast::Hasher::new_with_initial(crc);
    hasher.update(data);
    hasher.finalize()
}

/// Allocates a new streaming SHA-256 context on the heap.
/// Must be released with either `pulsedrop_sha256_finalize` or `pulsedrop_sha256_free`.
#[unsafe(no_mangle)]
pub extern "C" fn pulsedrop_sha256_new() -> *mut c_void {
    Box::into_raw(Box::new(Sha256::new())).cast()
}

/// Feeds bytes into an active streaming SHA-256 context.
/// Returns `0` on success or a negative error code on invalid pointers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pulsedrop_sha256_update(
    ctx: *mut c_void,
    ptr: *const u8,
    len: usize,
) -> i32 {
    if ctx.is_null() {
        return -1;
    }
    if len == 0 {
        return 0;
    }
    if ptr.is_null() {
        return -2;
    }
    let hasher = unsafe { &mut *ctx.cast::<Sha256>() };
    let data = unsafe { slice::from_raw_parts(ptr, len) };
    hasher.update(data);
    0
}

/// Consumes a streaming SHA-256 context and writes the 32-byte digest into `out_32`.
/// Returns `0` on success or a negative error code on invalid pointers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pulsedrop_sha256_finalize(ctx: *mut c_void, out_32: *mut u8) -> i32 {
    if ctx.is_null() {
        return -1;
    }
    let hasher = unsafe { Box::from_raw(ctx.cast::<Sha256>()) };
    if out_32.is_null() {
        return -2;
    }
    let digest = hasher.finalize();
    unsafe {
        std::ptr::copy_nonoverlapping(digest.as_ptr(), out_32, 32);
    }
    0
}

/// Frees an unfinalized streaming SHA-256 context. Safe to call with null.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn pulsedrop_sha256_free(ctx: *mut c_void) {
    if !ctx.is_null() {
        unsafe {
            drop(Box::from_raw(ctx.cast::<Sha256>()));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn crc32_matches_standard_vector_across_splits() {
        let input = b"123456789";
        let full = unsafe { pulsedrop_crc32_update(0, input.as_ptr(), input.len()) };
        assert_eq!(full, 0xCBF4_3926);

        let part1 = unsafe { pulsedrop_crc32_update(0, input[..4].as_ptr(), 4) };
        let part2 = unsafe { pulsedrop_crc32_update(part1, input[4..].as_ptr(), 5) };
        assert_eq!(part2, 0xCBF4_3926);
    }

    #[test]
    fn sha256_streaming_matches_oneshot() {
        let ctx = pulsedrop_sha256_new();
        assert!(!ctx.is_null());
        assert_eq!(unsafe { pulsedrop_sha256_update(ctx, b"hello ".as_ptr(), 6) }, 0);
        assert_eq!(unsafe { pulsedrop_sha256_update(ctx, b"world".as_ptr(), 5) }, 0);
        let mut out = [0u8; 32];
        assert_eq!(unsafe { pulsedrop_sha256_finalize(ctx, out.as_mut_ptr()) }, 0);

        let expected = Sha256::digest(b"hello world");
        assert_eq!(out, expected[..]);
    }
}

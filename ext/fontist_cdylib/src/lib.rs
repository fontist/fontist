//! The fontist product kernel's C ABI for the Ruby `:ffi` tier.
//!
//! Mirrors the magnus extension's operation surface without linking Ruby:
//! `fontist_abi_version`, `fontist_kernel_rev` and one `fontist_call` entry
//! point carrying the shared JSON protocol (fontist_kernel::call), plus
//! `fontist_result_free`. The Ruby side (`lib/fontist/ffi.rb`) loads the
//! library with the optional `ffi` gem and wraps the responses into the same
//! typed objects the magnus tier returns.

use std::ffi::c_char;
use std::slice;

pub const ABI_VERSION: u32 = 1;

/// The ABI version this library speaks.
#[no_mangle]
pub extern "C" fn fontist_abi_version() -> u32 {
    ABI_VERSION
}

/// The fontist-rs rev this library was compiled against, as a
/// NUL-terminated static string. The Ruby `:ffi` tier refuses a library that
/// lacks this symbol or reports another rev than the gem's pin.
#[no_mangle]
pub extern "C" fn fontist_kernel_rev() -> *const c_char {
    use std::sync::OnceLock;

    static REV: OnceLock<std::ffi::CString> = OnceLock::new();
    REV.get_or_init(|| {
        std::ffi::CString::new(fontist_kernel::KERNEL_REV).expect("kernel rev has no NUL")
    })
    .as_ptr()
}

/// Run one kernel operation. The request is UTF-8 JSON in `input`;
/// `out_ptr`/`out_len` receive an allocated JSON response (or the error
/// message on failure), freed with [`fontist_result_free`].
///
/// Returns 0 on success, 1 on a kernel error, 2 on a caught panic.
///
/// # Safety
/// `input` must point to `input_len` readable bytes (may be null when
/// `input_len` is 0); `out_ptr` and `out_len` must be valid writable
/// pointers. The returned buffer must be freed once with
/// `fontist_result_free(ptr, len)`.
#[no_mangle]
pub unsafe extern "C" fn fontist_call(
    op: u32,
    input: *const u8,
    input_len: usize,
    out_ptr: *mut *mut u8,
    out_len: *mut usize,
) -> i32 {
    let result = if input_len > 0 && input.is_null() {
        Err(fontist_kernel::Failure::Error("null input".to_string()))
    } else {
        let bytes = if input_len == 0 {
            &[][..]
        } else {
            slice::from_raw_parts(input, input_len)
        };
        fontist_kernel::call(op, bytes)
    };

    let (status, payload) = match result {
        Ok(payload) => (0, payload),
        Err(failure) => {
            let status = if matches!(failure, fontist_kernel::Failure::Panic) {
                2
            } else {
                1
            };
            (status, failure.message().as_bytes().to_vec())
        }
    };

    let boxed = payload.into_boxed_slice();
    let len = boxed.len();
    let ptr = Box::into_raw(boxed) as *mut u8;
    if !out_ptr.is_null() {
        *out_ptr = ptr;
    }
    if !out_len.is_null() {
        *out_len = len;
    }
    status
}

/// Free the response buffer [`fontist_call`] allocated.
///
/// # Safety
/// `ptr` must come from `fontist_call` and not have been freed yet.
#[no_mangle]
pub unsafe extern "C" fn fontist_result_free(ptr: *mut u8, len: usize) {
    if ptr.is_null() {
        return;
    }
    let slice = std::ptr::slice_from_raw_parts_mut(ptr, len);
    drop(Box::from_raw(slice));
}

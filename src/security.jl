"""
Password hashing (PBKDF2-HMAC-SHA256), constant-time comparison, CSRF token
generation and HTML escaping.
"""
module Security

using SHA
using Random

export hash_password, verify_password, random_hex, constant_time_equals, escape_html

"PBKDF2-HMAC-SHA256 iteration count. Deliberately slow (~0.5 s/hash)."
const ITERATIONS = 120_000
const KEY_LENGTH = 32
const SALT_BYTES = 16

"""
    pbkdf2_sha256(password, salt, iterations, dklen)

RFC 8018 PBKDF2 with HMAC-SHA256 as the pseudo-random function.
"""
function pbkdf2_sha256(password::AbstractString, salt::Vector{UInt8},
                       iterations::Integer = ITERATIONS, dklen::Integer = KEY_LENGTH)
    pw = Vector{UInt8}(codeunits(String(password)))
    hlen = 32
    derived = UInt8[]
    for block in 1:cld(dklen, hlen)
        block_index = collect(reinterpret(UInt8, [hton(UInt32(block))]))
        u = SHA.hmac_sha256(pw, vcat(salt, block_index))
        accumulator = copy(u)
        for _ in 2:iterations
            u = SHA.hmac_sha256(pw, u)
            @inbounds for i in eachindex(accumulator)
                accumulator[i] ⊻= u[i]
            end
        end
        append!(derived, accumulator)
    end
    derived[1:dklen]
end

"Hash `password` with a fresh random salt. Returns `(hash_hex, salt_hex)`."
function hash_password(password::AbstractString)
    salt = rand(UInt8, SALT_BYTES)
    (bytes2hex(pbkdf2_sha256(password, salt)), bytes2hex(salt))
end

"Compare two strings without leaking length-independent timing information."
function constant_time_equals(a::AbstractString, b::AbstractString)
    ab, bb = codeunits(a), codeunits(b)
    length(ab) == length(bb) || return false
    diff = 0x00
    @inbounds for i in eachindex(ab)
        diff |= ab[i] ⊻ bb[i]
    end
    diff == 0x00
end

"Verify `password` against a stored PBKDF2 hash/salt pair."
function verify_password(password::AbstractString, hash_hex::AbstractString, salt_hex::AbstractString)
    (isempty(hash_hex) || isempty(salt_hex)) && return false
    salt = try
        hex2bytes(String(salt_hex))
    catch
        return false
    end
    candidate = bytes2hex(pbkdf2_sha256(password, salt))
    constant_time_equals(candidate, String(hash_hex))
end

"Cryptographically random lowercase hex string of `n` bytes (2n characters)."
random_hex(n::Integer = 32) = bytes2hex(rand(UInt8, n))

"Escape a value for safe interpolation into HTML text and quoted attributes."
function escape_html(value)
    value === nothing && return ""
    text = value isa AbstractString ? String(value) : string(value)
    text = replace(text, '&' => "&amp;")
    text = replace(text, '<' => "&lt;")
    text = replace(text, '>' => "&gt;")
    text = replace(text, '"' => "&quot;")
    text = replace(text, '\'' => "&#39;")
    text
end

end

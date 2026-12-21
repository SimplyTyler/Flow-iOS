// SPDX-License-Identifier: GPL-3.0-only
package io.github.aedev.flow.utils.protobuf

/** Kotlin/JS storage for the bytes written by Flow's ProtobufWriter. */
internal class ByteArrayOutputStream(capacity: Int) {
    private val bytes = ArrayList<Byte>(capacity)
    fun write(value: Int) { bytes.add(value.toByte()) }
    fun write(data: ByteArray) { bytes.addAll(data.asList()) }
    fun toByteArray(): ByteArray = bytes.toByteArray()
}

package com.fitrace.runner

import org.junit.Assert.assertEquals
import org.junit.Test

class LikeToastTest {

    @Test
    fun `likes arriving while the toast is showing are merged into it`() {
        val first = mergeLikeToast(null, "Kenji", 1_000)
        assertEquals(LikeToast(listOf("Kenji"), 1_000), first)

        // 另一個人：併進同一則，最新的在前，計時重來
        val second = mergeLikeToast(first, "Eliud", 2_500)
        assertEquals(LikeToast(listOf("Eliud", "Kenji"), 2_500), second)

        // 同一個人再按一次不重複列名
        assertEquals(listOf("Kenji", "Eliud"), mergeLikeToast(second, "Kenji", 3_000).names)
    }

    @Test
    fun `a like after the toast has expired starts a new one`() {
        val old = LikeToast(listOf("Kenji", "Eliud"), 1_000)
        assertEquals(LikeToast(listOf("Sarah"), 1_000 + LIKE_TOAST_MS), mergeLikeToast(old, "Sarah", 1_000 + LIKE_TOAST_MS))
    }
}

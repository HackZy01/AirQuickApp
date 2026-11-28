@file:OptIn(ExperimentalMaterial3ExpressiveApi::class)

package com.yyyywaiwai.airquick

import androidx.compose.animation.ContentTransform
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.snap
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize

// Mirrors the native Reduce Motion setting; fades keep animating when it is on.
val LocalReduceMotion = staticCompositionLocalOf { false }

@Composable
fun <T> aqSpatial(): FiniteAnimationSpec<T> =
    if (LocalReduceMotion.current) snap() else MaterialTheme.motionScheme.defaultSpatialSpec()

@Composable
fun <T> aqFastSpatial(): FiniteAnimationSpec<T> =
    if (LocalReduceMotion.current) snap() else MaterialTheme.motionScheme.fastSpatialSpec()

@Composable
fun <T> aqEffects(): FiniteAnimationSpec<T> = MaterialTheme.motionScheme.defaultEffectsSpec()

@Composable
fun <T> aqFastEffects(): FiniteAnimationSpec<T> = MaterialTheme.motionScheme.fastEffectsSpec()

// Transition builders. transitionSpec lambdas are not @Composable, so these are
// resolved during composition and the resolved transforms are captured by the lambda.

/** Forward/backward pair for a shared-axis X slide + fade (pages, tabs). */
@Composable
fun aqSharedAxisTransitions(): Pair<ContentTransform, ContentTransform> {
    val effects = MaterialTheme.motionScheme.defaultEffectsSpec<Float>()
    if (LocalReduceMotion.current) {
        val fade = fadeIn(effects).togetherWith(fadeOut(effects))
        return fade to fade
    }
    val spatial = MaterialTheme.motionScheme.defaultSpatialSpec<IntOffset>()
    val forward = (slideInHorizontally(spatial) { it / 10 } + fadeIn(effects))
        .togetherWith(slideOutHorizontally(spatial) { -it / 10 } + fadeOut(effects))
    val backward = (slideInHorizontally(spatial) { -it / 10 } + fadeIn(effects))
        .togetherWith(slideOutHorizontally(spatial) { it / 10 } + fadeOut(effects))
    return forward to backward
}

/** Plain fade, keeping a size transform so AnimatedContent still animates its bounds. */
@Composable
fun aqFadeSwap(clipSize: Boolean = true): ContentTransform {
    val sizeSpec = aqSpatial<IntSize>()
    return ContentTransform(
        targetContentEnter = fadeIn(aqEffects()),
        initialContentExit = fadeOut(aqEffects()),
        sizeTransform = SizeTransform(clip = clipSize) { _, _ -> sizeSpec },
    )
}

/** Cross-fade with no size transform, for fixed-size slots such as TransferIndicator. */
@Composable
fun aqFadeSwapFlat(): ContentTransform =
    fadeIn(aqEffects()).togetherWith(fadeOut(aqEffects()))

/** Onboarding exit: fade + slight rise; the app only fades in. */
@Composable
fun aqOnboardingTransition(): ContentTransform =
    fadeIn(aqEffects()).togetherWith(
        fadeOut(aqEffects()) + if (LocalReduceMotion.current) ExitTransition.None
        else slideOutVertically(aqSpatial()) { -it / 20 })

/** Terminal badge pop (scale + fade in, fade out). */
@Composable
fun aqBadgeTransform(): ContentTransform =
    (fadeIn(aqEffects()) + if (LocalReduceMotion.current) EnterTransition.None else scaleIn(aqSpatial()))
        .togetherWith(fadeOut(aqEffects()))

@Composable
fun aqFadeScaleIn(): EnterTransition =
    fadeIn(aqEffects()) + if (LocalReduceMotion.current) EnterTransition.None else scaleIn(aqSpatial())

@Composable
fun aqFadeScaleOut(): ExitTransition =
    fadeOut(aqEffects()) + if (LocalReduceMotion.current) ExitTransition.None else scaleOut(aqSpatial())

@Composable
fun aqExpandFade(): EnterTransition =
    fadeIn(aqEffects()) + if (LocalReduceMotion.current) EnterTransition.None else expandVertically(aqSpatial())

@Composable
fun aqShrinkFade(): ExitTransition =
    fadeOut(aqEffects()) + if (LocalReduceMotion.current) ExitTransition.None else shrinkVertically(aqSpatial())

@Composable
fun aqSlideBarIn(): EnterTransition =
    fadeIn(aqEffects()) + if (LocalReduceMotion.current) EnterTransition.None else slideInVertically(aqSpatial()) { it }

@Composable
fun aqSlideBarOut(): ExitTransition =
    fadeOut(aqEffects()) + if (LocalReduceMotion.current) ExitTransition.None else slideOutVertically(aqSpatial()) { it }

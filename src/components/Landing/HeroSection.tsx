import React, { useEffect, useState, useRef } from "react";
import { motion, useScroll, useTransform, useSpring, useMotionValue } from "framer-motion";
import { Button } from "@/components/ui/button";
import {
  ArrowRight,
  Play,
  CheckCircle,
  Star,
  Utensils,
  ChefHat,
  Receipt,
  Flame,
  Users,
  Sparkles,
} from "lucide-react";
import { useNavigate } from "react-router-dom";

export const HeroSection: React.FC = () => {
  const navigate = useNavigate();
  const [isVisible, setIsVisible] = useState(false);
  const sectionRef = useRef<HTMLElement>(null);

  // Scroll-driven 3D perspective transforms
  const { scrollYProgress } = useScroll({
    target: sectionRef,
    offset: ["start start", "end start"],
  });

  const scrollRotateX = useTransform(scrollYProgress, [0, 1], [0, 18]);
  const scrollScale = useTransform(scrollYProgress, [0, 1], [1, 0.94]);
  const scrollY = useTransform(scrollYProgress, [0, 1], [0, 70]);
  const floatY1 = useTransform(scrollYProgress, [0, 1], [0, -60]);
  const floatY2 = useTransform(scrollYProgress, [0, 1], [0, -90]);

  // Interactive mouse spring tilt
  const mouseX = useMotionValue(0);
  const mouseY = useMotionValue(0);
  const springRotateY = useSpring(mouseX, { stiffness: 120, damping: 20 });
  const springRotateX = useSpring(mouseY, { stiffness: 120, damping: 20 });

  const handleMouseMove = (e: React.MouseEvent<HTMLDivElement>) => {
    const rect = e.currentTarget.getBoundingClientRect();
    const x = (e.clientX - rect.left) / rect.width - 0.5;
    const y = (e.clientY - rect.top) / rect.height - 0.5;
    mouseX.set(x * 14);
    mouseY.set(y * -14);
  };

  const handleMouseLeave = () => {
    mouseX.set(0);
    mouseY.set(0);
  };

  useEffect(() => {
    setIsVisible(true);
  }, []);

  // Stats with animated counting
  const stats = [
    { number: "500+", label: "Happy Restaurants", delay: 0 },
    { number: "100k+", label: "Orders Processed", delay: 100 },
    { number: "99.9%", label: "Uptime Guarantee", delay: 200 },
    { number: "4.9★", label: "Customer Rating", delay: 300 },
  ];

  return (
    <section
      id="hero"
      ref={sectionRef}
      className="relative min-h-screen flex items-center justify-center overflow-hidden pt-20 pb-8"
    >
      {/* Animated Background */}
      <div className="absolute inset-0 landing-hero-bg">
        {/* Decorative blobs */}
        <div className="absolute top-20 right-10 w-72 h-72 landing-blob-1 rounded-full blur-3xl opacity-60" />
        <div className="absolute bottom-20 left-10 w-96 h-96 landing-blob-2 rounded-full blur-3xl opacity-50" />
        <div className="absolute top-1/2 left-1/3 w-64 h-64 landing-blob-3 rounded-full blur-3xl opacity-40" />

        {/* Floating decorative elements — desktop outer safe margins only */}
        <div className="hidden 2xl:flex absolute top-24 left-3 animate-float-slow animation-delay-500 pointer-events-none">
          <div className="w-10 h-10 rounded-xl bg-gradient-to-br from-[#FF6B6B] to-[#FF8E8E] flex items-center justify-center shadow-lg opacity-90">
            <Utensils className="w-5 h-5 text-white" />
          </div>
        </div>
        <div className="hidden xl:flex absolute top-24 right-6 animate-float animation-delay-1000 pointer-events-none">
          <div className="w-11 h-11 rounded-xl bg-gradient-to-br from-[#6BCB77] to-[#4CAF50] flex items-center justify-center shadow-lg opacity-90">
            <ChefHat className="w-5 h-5 text-white" />
          </div>
        </div>
        <div className="hidden xl:flex absolute bottom-20 right-10 animate-float-slow animation-delay-1500 pointer-events-none">
          <div className="w-10 h-10 rounded-lg bg-gradient-to-br from-[#FFD93D] to-[#FFC107] flex items-center justify-center shadow-lg opacity-90">
            <Receipt className="w-5 h-5 text-[#2D3A5F]" />
          </div>
        </div>
        <div className="hidden xl:flex absolute bottom-20 left-10 animate-float animation-delay-2000 pointer-events-none">
          <div className="w-10 h-10 rounded-full bg-gradient-to-br from-[#2D3A5F] to-[#3d4d7a] flex items-center justify-center shadow-lg opacity-90">
            <Star className="w-5 h-5 text-white" />
          </div>
        </div>
      </div>

      <div className="relative z-10 container mx-auto px-4 sm:px-6 lg:px-8 py-6 lg:py-8">
        <div className="grid lg:grid-cols-2 gap-10 lg:gap-12 items-center">
          {/* Left Content */}
          <div
            className={`space-y-5 sm:space-y-6 ${isVisible ? "animate-fade-in-left" : "opacity-0"}`}
          >
            {/* Badge */}
            <div className="inline-flex items-center gap-3 px-4 py-1.5 bg-white/80 dark:bg-[#2D3A5F]/80 backdrop-blur-sm rounded-full shadow-md border border-[#FF6B6B]/20">
              <span className="flex h-3 w-3 relative">
                <span className="animate-ping absolute inline-flex h-3 w-3 rounded-full bg-[#6BCB77] opacity-75"></span>
                <span className="relative inline-flex rounded-full h-3 w-3 bg-[#6BCB77]"></span>
              </span>
              <span className="text-sm font-semibold text-[#2D3A5F] dark:text-gray-200">
                #1 Restaurant Management Platform in India
              </span>
            </div>

            {/* Headline */}
            <div className="space-y-3">
              <h1 className="text-4xl sm:text-5xl lg:text-6xl font-bold leading-[1.1] tracking-tight">
                <span className="text-[#2D3A5F] dark:text-white">Run Your</span>
                <br />
                <span className="landing-gradient-text">Restaurant</span>
                <br />
                <span className="text-[#2D3A5F] dark:text-white">
                  Like a Pro
                </span>
              </h1>
              <p className="text-base sm:text-lg text-gray-600 dark:text-gray-300 max-w-lg leading-relaxed">
                All-in-one platform to manage orders, inventory, staff, and
                analytics. Trusted by{" "}
                <span className="font-semibold text-[#FF6B6B]">
                  500+ restaurants
                </span>{" "}
                across India.
              </p>

              {/* Anchoring Bias — Value Proposition */}
              <div className="inline-flex flex-wrap items-center gap-1.5 sm:gap-2 px-3 sm:px-4 py-1.5 bg-gradient-to-r from-[#6BCB77]/10 to-[#FFD93D]/10 rounded-xl border border-[#6BCB77]/20">
                <span className="text-xs sm:text-sm font-bold text-[#2D3A5F] dark:text-white">
                  Worth ₹50,000+ in features.
                </span>
                <span className="text-xs sm:text-sm font-bold text-[#FF6B6B]">
                  Starts at just ₹7/day (₹208/mo).
                </span>
              </div>
            </div>

            {/* CTA Buttons */}
            <div className="flex flex-col sm:flex-row gap-3 sm:gap-4">
              <Button
                size="lg"
                className="landing-btn-primary w-full sm:w-auto text-base sm:text-lg px-6 sm:px-8 py-4 sm:py-5 rounded-2xl font-semibold group justify-center"
                onClick={() => navigate("/auth")}
              >
                Start Your Free 30-Day Trial
                <ArrowRight className="ml-2 w-5 h-5 group-hover:translate-x-1 transition-transform" />
              </Button>
              <Button
                size="lg"
                variant="outline"
                className="w-full sm:w-auto text-base sm:text-lg px-6 sm:px-8 py-4 sm:py-5 rounded-2xl font-semibold border-2 border-[#2D3A5F] text-[#2D3A5F] hover:bg-[#2D3A5F] hover:text-white dark:border-gray-300 dark:text-gray-200 dark:hover:bg-gray-200 dark:hover:text-[#2D3A5F] group justify-center"
                onClick={() => navigate("/live-experience")}
              >
                <Sparkles className="mr-2 w-5 h-5 text-[#F26722] group-hover:scale-110 transition-transform" />
                Live Demo Experience
              </Button>
            </div>

            {/* Trust Badges */}
            <p className="text-xs text-gray-500 dark:text-gray-400 -mt-1 sm:-mt-2">
              No credit card. No commitment. Just results.
            </p>
            <div className="flex flex-wrap gap-4 sm:gap-6 text-xs sm:text-sm">
              {[
                "No credit card required",
                "30-day free trial",
                "Cancel anytime",
              ].map((item, index) => (
                <div
                  key={index}
                  className="flex items-center gap-2 text-gray-600 dark:text-gray-400"
                >
                  <CheckCircle className="w-5 h-5 text-[#6BCB77]" />
                  <span className="text-sm font-medium">{item}</span>
                </div>
              ))}
            </div>

            {/* Social Proof — Live counter */}
            <div className="landing-social-proof-counter inline-flex items-center gap-2 px-4 py-2 bg-white/80 dark:bg-[#2D3A5F]/50 rounded-full shadow-sm border border-gray-200 dark:border-gray-700">
              <span className="flex h-2 w-2 relative">
                <span className="animate-ping absolute inline-flex h-2 w-2 rounded-full bg-[#6BCB77] opacity-75"></span>
                <span className="relative inline-flex rounded-full h-2 w-2 bg-[#6BCB77]"></span>
              </span>
              <Users className="w-4 h-4 text-[#FF6B6B]" />
              <span className="text-xs text-[#2D3A5F] dark:text-gray-200 font-medium">
                <span className="font-bold text-[#FF6B6B]">12 restaurants</span>{" "}
                joined today
              </span>
            </div>
          </div>

          {/* Right Content - Interactive 3D Scroll Dashboard Preview */}
          <div
            className={`relative ${isVisible ? "animate-fade-in-right animation-delay-300" : "opacity-0"}`}
            style={{ perspective: 1200 }}
          >
            {/* Dashboard Mockup with 3D Scroll & Mouse Parallax */}
            <motion.div
              style={{
                rotateX: scrollRotateX,
                rotateY: springRotateY,
                scale: scrollScale,
                y: scrollY,
                transformStyle: "preserve-3d",
              }}
              onMouseMove={handleMouseMove}
              onMouseLeave={handleMouseLeave}
              className="relative transition-shadow duration-300 will-change-transform cursor-pointer"
            >
              {/* Main Dashboard Card */}
              <div className="landing-glass-card rounded-3xl p-5 sm:p-6 shadow-2xl backdrop-blur-xl border border-white/50 dark:border-white/10 relative overflow-hidden">
                {/* Subtle sheen highlight */}
                <div className="absolute -top-24 -left-24 w-48 h-48 bg-white/20 dark:bg-white/5 rounded-full blur-2xl pointer-events-none" />

                {/* Dashboard Header */}
                <div className="flex items-center justify-between mb-4 sm:mb-5">
                  <div className="flex items-center gap-3">
                    <div className="w-10 h-10 rounded-xl landing-coral-gradient flex items-center justify-center shadow-md">
                      <Utensils className="w-5 h-5 text-white" />
                    </div>
                    <div>
                      <h3 className="font-bold text-[#2D3A5F] dark:text-white">
                        RMS Pro Dashboard
                      </h3>
                      <p className="text-xs text-gray-500 dark:text-gray-400">
                        Real-time Overview
                      </p>
                    </div>
                  </div>
                  <div className="flex gap-2">
                    <div className="w-3 h-3 rounded-full bg-[#FF6B6B]" />
                    <div className="w-3 h-3 rounded-full bg-[#FFD93D]" />
                    <div className="w-3 h-3 rounded-full bg-[#6BCB77]" />
                  </div>
                </div>

                {/* Stats Grid */}
                <div className="grid grid-cols-2 gap-3 sm:gap-4 mb-4 sm:mb-5">
                  {[
                    {
                      label: "Today's Sales",
                      value: "₹45,230",
                      change: "+12%",
                      color: "#6BCB77",
                    },
                    {
                      label: "Active Orders",
                      value: "24",
                      change: "Live",
                      color: "#FF6B6B",
                    },
                    {
                      label: "Tables Occupied",
                      value: "18/25",
                      change: "72%",
                      color: "#FFD93D",
                    },
                    {
                      label: "Staff Online",
                      value: "12",
                      change: "Active",
                      color: "#2D3A5F",
                    },
                  ].map((stat, index) => (
                    <div
                      key={index}
                      className="bg-white/60 dark:bg-[#2D3A5F]/40 rounded-xl p-3 sm:p-3.5 border border-gray-100 dark:border-gray-700"
                    >
                      <p className="text-xs text-gray-500 dark:text-gray-400 mb-0.5">
                        {stat.label}
                      </p>
                      <p className="text-xl sm:text-2xl font-bold text-[#2D3A5F] dark:text-white">
                        {stat.value}
                      </p>
                      <span
                        className="text-xs font-medium px-2 py-0.5 rounded-full"
                        style={{
                          backgroundColor: `${stat.color}20`,
                          color: stat.color,
                        }}
                      >
                        {stat.change}
                      </span>
                    </div>
                  ))}
                </div>

                {/* Mini Chart Placeholder */}
                <div className="bg-gradient-to-r from-[#FF6B6B]/10 to-[#6BCB77]/10 rounded-xl p-3.5 sm:p-4 border border-gray-100 dark:border-gray-700">
                  <div className="flex items-center justify-between mb-2.5">
                    <span className="text-sm font-medium text-[#2D3A5F] dark:text-gray-200">
                      Revenue Trend
                    </span>
                    <span className="text-xs text-[#6BCB77] font-medium">
                      ↑ 23% this week
                    </span>
                  </div>
                  <div className="flex items-end gap-2 h-14">
                    {[40, 65, 45, 80, 55, 90, 75].map((height, i) => (
                      <div
                        key={i}
                        className="flex-1 rounded-t-md landing-coral-gradient opacity-80 hover:opacity-100 transition-opacity"
                        style={{ height: `${height}%` }}
                      />
                    ))}
                  </div>
                </div>
              </div>

              {/* Floating Notification Cards anchored outside card edges with safe margins */}
              <motion.div
                style={{ y: floatY1 }}
                className="hidden sm:block absolute -right-4 lg:-right-6 -top-10 animate-float-slow animation-delay-700 pointer-events-none"
              >
                <div className="bg-white/95 dark:bg-[#2D3A5F]/95 backdrop-blur-md rounded-xl p-3 shadow-xl border border-gray-100 dark:border-gray-700">
                  <div className="flex items-center gap-2">
                    <div className="w-8 h-8 rounded-lg bg-[#6BCB77]/20 flex items-center justify-center">
                      <CheckCircle className="w-4 h-4 text-[#6BCB77]" />
                    </div>
                    <div>
                      <p className="text-xs font-medium text-[#2D3A5F] dark:text-white">
                        New Order #1234
                      </p>
                      <p className="text-[10px] text-gray-500 dark:text-gray-400">
                        Just now
                      </p>
                    </div>
                  </div>
                </div>
              </motion.div>

              <motion.div
                style={{ y: floatY2 }}
                className="hidden sm:block absolute -left-4 lg:-left-6 -bottom-9 animate-float animation-delay-1000 pointer-events-none"
              >
                <div className="bg-white/95 dark:bg-[#2D3A5F]/95 backdrop-blur-md rounded-xl p-3 shadow-xl border border-gray-100 dark:border-gray-700">
                  <div className="flex items-center gap-2">
                    <div className="w-8 h-8 rounded-lg bg-[#FFD93D]/20 flex items-center justify-center">
                      <Star className="w-4 h-4 text-[#FFD93D]" />
                    </div>
                    <div>
                      <p className="text-xs font-medium text-[#2D3A5F] dark:text-white">
                        5-star Review!
                      </p>
                      <p className="text-[10px] text-gray-500 dark:text-gray-400">
                        From Table 7
                      </p>
                    </div>
                  </div>
                </div>
              </motion.div>
            </motion.div>
          </div>
        </div>

        {/* Stats Section */}
        <div
          className={`mt-8 lg:mt-10 ${isVisible ? "animate-fade-in-up animation-delay-500" : "opacity-0"}`}
        >
          <div className="grid grid-cols-2 md:grid-cols-4 gap-4 sm:gap-6 max-w-4xl mx-auto">
            {stats.map((stat, index) => (
              <div
                key={index}
                className="text-center p-4 landing-glass-card rounded-2xl landing-card-hover"
                style={{ animationDelay: `${stat.delay}ms` }}
              >
                <div className="text-3xl sm:text-4xl font-bold landing-stat-number mb-1">
                  {stat.number}
                </div>
                <div className="text-xs sm:text-sm text-gray-600 dark:text-gray-400">
                  {stat.label}
                </div>
              </div>
            ))}
          </div>
        </div>
      </div>

      {/* Wave Divider */}
      <div className="landing-wave-divider">
        <svg
          viewBox="0 0 1200 120"
          preserveAspectRatio="none"
          className="fill-white dark:fill-[#1A1A2E]"
        >
          <path d="M321.39,56.44c58-10.79,114.16-30.13,172-41.86,82.39-16.72,168.19-17.73,250.45-.39C823.78,31,906.67,72,985.66,92.83c70.05,18.48,146.53,26.09,214.34,3V120H0V95.8C57.1,118.92,156.63,69.08,321.39,56.44Z"></path>
        </svg>
      </div>
    </section>
  );
};

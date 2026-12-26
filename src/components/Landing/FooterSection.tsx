import React, { useState } from "react";
import {
  Mail,
  Phone,
  MapPin,
  MessageCircle,
  Play,
  CheckCircle2,
  ArrowRight,
} from "lucide-react";
import { Link } from "react-router-dom";

interface FooterLinkItem {
  name: string;
  href: string;
}

export const FooterSection: React.FC = () => {
  const currentYear = new Date().getFullYear();
  const [newsletterEmail, setNewsletterEmail] = useState("");
  const [subscribed, setSubscribed] = useState(false);

  const productLinks: FooterLinkItem[] = [
    { name: "POS System", href: "#features" },
    { name: "Inventory Management", href: "#features" },
    { name: "Staff Management", href: "#features" },
    { name: "CRM & Loyalty", href: "#features" },
    { name: "Analytics & Reports", href: "#features" },
    { name: "Revenue Management", href: "#features" },
  ];

  const supportLinks: FooterLinkItem[] = [
    { name: "How It Works", href: "#how-it-works" },
    { name: "Live Demo", href: "/live-experience" },
    { name: "FAQs & Help", href: "#faq" },
    { name: "Compare Plans", href: "#compare" },
    { name: "WhatsApp Support", href: "https://wa.me/918806957143" },
    { name: "Contact Support", href: "mailto:inquiry@swadeshisolutions.co.in" },
  ];

  const companyLinks: FooterLinkItem[] = [
    { name: "About Us", href: "#about" },
    { name: "Features", href: "#features" },
    { name: "Pricing", href: "#pricing" },
    { name: "Compare Competitors", href: "#compare" },
    { name: "Interactive Demo", href: "/live-experience" },
  ];

  const scrollToSection = (href: string) => {
    if (href.startsWith("#")) {
      const element = document.querySelector(href);
      if (element) {
        element.scrollIntoView({ behavior: "smooth" });
      }
    }
  };

  const renderFooterLink = (link: FooterLinkItem) => {
    const baseClass =
      "text-gray-400 hover:text-[#FF6B6B] transition-colors text-left";

    if (link.href.startsWith("#")) {
      return (
        <button
          type="button"
          onClick={() => scrollToSection(link.href)}
          className={baseClass}
        >
          {link.name}
        </button>
      );
    }

    if (link.href.startsWith("/")) {
      return (
        <Link to={link.href} className={baseClass}>
          {link.name}
        </Link>
      );
    }

    const isExternalHttp = link.href.startsWith("http");
    return (
      <a
        href={link.href}
        target={isExternalHttp ? "_blank" : undefined}
        rel={isExternalHttp ? "noopener noreferrer" : undefined}
        className={baseClass}
      >
        {link.name}
      </a>
    );
  };

  const handleNewsletterSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!newsletterEmail.trim()) return;
    setSubscribed(true);
    setNewsletterEmail("");
  };

  return (
    <footer className="bg-[#1A1A2E] text-white">
      {/* Main Footer */}
      <div className="container mx-auto px-4 sm:px-6 lg:px-8 py-16">
        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-5 gap-12">
          {/* Company Info */}
          <div className="lg:col-span-2">
            <div className="flex items-center gap-3 mb-6">
              <div className="w-12 h-12 rounded-2xl landing-coral-gradient flex items-center justify-center shadow-lg">
                <svg
                  xmlns="http://www.w3.org/2000/svg"
                  width="28"
                  height="28"
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="white"
                  strokeWidth="2"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                >
                  <path d="M17 11V3a1 1 0 0 0-1-1H8a1 1 0 0 0-1 1v18a1 1 0 0 0 1 1h8a1 1 0 0 0 1-1v-8"></path>
                  <path d="m12 12 4 4"></path>
                  <path d="M20 12h-8"></path>
                </svg>
              </div>
              <div>
                <span className="text-2xl font-bold">Swadeshi</span>
                <span className="text-2xl font-bold text-[#FF6B6B]">
                  {" "}
                  Solutions
                </span>
              </div>
            </div>

            <p className="text-gray-400 mb-6 leading-relaxed max-w-md">
              India's most comprehensive restaurant and hotel management
              platform. Built for Indian businesses, by Indian innovators.
              Trusted by 500+ restaurants nationwide.
            </p>

            {/* Contact Info */}
            <div className="space-y-3 mb-6">
              <a
                href="tel:+918308903224"
                className="flex items-center gap-3 text-gray-400 hover:text-[#FF6B6B] transition-colors"
              >
                <Phone className="w-5 h-5" />
                <span>+91 8308903224</span>
              </a>
              <a
                href="mailto:inquiry@swadeshisolutions.co.in"
                className="flex items-center gap-3 text-gray-400 hover:text-[#FF6B6B] transition-colors"
              >
                <Mail className="w-5 h-5" />
                <span>inquiry@swadeshisolutions.co.in</span>
              </a>
              <div className="flex items-start gap-3 text-gray-400">
                <MapPin className="w-5 h-5 flex-shrink-0 mt-0.5" />
                <span>Satara, MH 412803</span>
              </div>
            </div>

            {/* Quick Contact & Demo Actions */}
            <div className="flex flex-wrap gap-2.5">
              <a
                href="https://wa.me/918806957143"
                target="_blank"
                rel="noopener noreferrer"
                aria-label="Chat on WhatsApp"
                className="inline-flex items-center gap-2 px-3.5 py-2 rounded-xl bg-white/10 hover:bg-[#25D366] text-xs font-medium text-white transition-all duration-300"
              >
                <MessageCircle className="w-4 h-4" />
                <span>WhatsApp</span>
              </a>
              <a
                href="mailto:inquiry@swadeshisolutions.co.in"
                aria-label="Send email to Swadeshi Solutions"
                className="inline-flex items-center gap-2 px-3.5 py-2 rounded-xl bg-white/10 hover:bg-[#FF6B6B] text-xs font-medium text-white transition-all duration-300"
              >
                <Mail className="w-4 h-4" />
                <span>Email</span>
              </a>
              <Link
                to="/live-experience"
                aria-label="Try Live Demo"
                className="inline-flex items-center gap-2 px-3.5 py-2 rounded-xl bg-white/10 hover:bg-[#FF6B6B] text-xs font-medium text-white transition-all duration-300"
              >
                <Play className="w-4 h-4" />
                <span>Live Demo</span>
              </Link>
            </div>
          </div>

          {/* Products */}
          <div>
            <h3 className="text-lg font-semibold mb-6 text-white">Products</h3>
            <ul className="space-y-3">
              {productLinks.map((link, index) => (
                <li key={index}>{renderFooterLink(link)}</li>
              ))}
            </ul>
          </div>

          {/* Support */}
          <div>
            <h3 className="text-lg font-semibold mb-6 text-white">Support</h3>
            <ul className="space-y-3">
              {supportLinks.map((link, index) => (
                <li key={index}>{renderFooterLink(link)}</li>
              ))}
            </ul>
          </div>

          {/* Company */}
          <div>
            <h3 className="text-lg font-semibold mb-6 text-white">Company</h3>
            <ul className="space-y-3">
              {companyLinks.map((link, index) => (
                <li key={index}>{renderFooterLink(link)}</li>
              ))}
            </ul>

            {/* Newsletter signup */}
            <div className="mt-8">
              <h4 className="font-semibold mb-3 text-white">Stay Updated</h4>
              {subscribed ? (
                <div className="flex items-center gap-2 px-3.5 py-2.5 rounded-xl bg-emerald-500/15 border border-emerald-400/30 text-emerald-300 text-xs">
                  <CheckCircle2 className="w-4 h-4 flex-shrink-0" />
                  <span>Subscribed! We&apos;ll send product updates to your inbox.</span>
                </div>
              ) : (
                <form onSubmit={handleNewsletterSubmit} className="flex gap-2">
                  <input
                    type="email"
                    required
                    value={newsletterEmail}
                    onChange={(e) => setNewsletterEmail(e.target.value)}
                    placeholder="Your email"
                    aria-label="Email address for updates"
                    className="flex-1 min-w-0 px-4 py-2 rounded-xl bg-white/10 border border-white/20 text-white placeholder-gray-500 focus:outline-none focus:border-[#FF6B6B] transition-colors text-sm"
                  />
                  <button
                    type="submit"
                    aria-label="Subscribe for updates"
                    className="px-4 py-2 bg-[#FF6B6B] hover:bg-[#e85555] rounded-xl transition-colors"
                  >
                    <ArrowRight className="w-4 h-4" />
                  </button>
                </form>
              )}
            </div>
          </div>
        </div>
      </div>

      {/* Bottom Bar */}
      <div className="border-t border-white/10">
        <div className="container mx-auto px-4 sm:px-6 lg:px-8 py-6">
          <div className="flex flex-col md:flex-row justify-between items-center gap-4">
            <p className="text-gray-400 text-sm">
              © {currentYear} Swadeshi Solutions. All rights reserved.
            </p>

            <div className="flex flex-wrap gap-6 text-sm text-gray-400">
              <Link
                to="/privacy"
                className="hover:text-[#FF6B6B] transition-colors"
              >
                Privacy Policy
              </Link>
              <Link
                to="/terms"
                className="hover:text-[#FF6B6B] transition-colors"
              >
                Terms of Service
              </Link>
              <Link
                to="/refund"
                className="hover:text-[#FF6B6B] transition-colors"
              >
                Refund Policy
              </Link>
              <Link
                to="/return"
                className="hover:text-[#FF6B6B] transition-colors"
              >
                Return Policy
              </Link>
              <Link
                to="/shipping"
                className="hover:text-[#FF6B6B] transition-colors"
              >
                Shipping Policy
              </Link>
            </div>

            {/* Made in India badge */}
            <div className="flex items-center gap-2 text-sm">
              <span className="text-gray-400">Made with</span>
              <span className="text-[#FF6B6B]">❤️</span>
              <span className="text-gray-400">in India</span>
              <span className="text-lg">🇮🇳</span>
            </div>
          </div>
        </div>
      </div>
    </footer>
  );
};

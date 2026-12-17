import { useEffect, useState } from 'react';
import { Sidebar } from './components/Sidebar';
import { Header } from './components/Header';
import { OverviewView } from './components/OverviewView';
import { PartnersView } from './components/PartnersView';
import { EquipmentView } from './components/EquipmentView';
import { MedicinesView } from './components/MedicinesView';
import { CouponsView } from './components/CouponsView';
import { SiteContentView } from './components/SiteContentView';
import { countPendingPartners } from './lib/partners';
import { channelName, countNeedsAssignment, debounce } from './lib/orders';
import { supabase } from './lib/supabase';
import { OrdersView, type OrdersQuick } from './components/orders/OrdersView';
import { LiveOperationsView } from './components/LiveOperationsView';
import { BedOccupancyView } from './components/BedOccupancyView';
import { PayoutsLedgerView } from './components/PayoutsLedgerView';
import { ComplianceView } from './components/ComplianceView';
import { AnalyticsView } from './components/AnalyticsView';
import { ServicesCatalogView } from './components/ServicesCatalogView';
import { TeamView } from './components/TeamView';
import { NotificationsView } from './components/NotificationsView';
import { PaymentTestView } from './components/PaymentTestView';
import { CustomersView } from './components/customers/CustomersView';
import { AdminLogin } from './components/AdminLogin';
import { EmptyState } from './components/EmptyState';
import { ChevronRight, LifeBuoy, Siren } from 'lucide-react';
import { OrderDetail } from './components/orders/OrderDetail';
import { countOpenSos, desktopNotify, playAlarm, type NotificationRecord, type SosAlert } from './lib/features';
import { canOpen, useAdminSession } from './lib/adminAuth';
import type { NavSection } from './types/admin';
import './App.css';

export function App() {
  const { status, session, access, signOut } = useAdminSession();
  const [section, setSection] = useState<NavSection>('overview');
  const [isSidebarCollapsed, setIsSidebarCollapsed] = useState<boolean>(false);
  const [pendingPartners, setPendingPartners] = useState(0);
  const [needsAssignment, setNeedsAssignment] = useState(0);
  const [ordersQuick, setOrdersQuick] = useState<OrdersQuick>('all');
  const [openSos, setOpenSos] = useState(0);
  const [notifOrder, setNotifOrder] = useState<string | null>(null);

  // Sub-admins open only their sections (the database enforces the same list);
  // anything else — a stale or deep link, a notification — falls back to Overview.
  const allowed = (s: NavSection) => canOpen(access, s);
  const currentSection: NavSection = allowed(section) ? section : 'overview';
  const setCurrentSection = (s: NavSection) => setSection(allowed(s) ? s : 'overview');
  const canVerify = allowed('verification');
  const canOrders = allowed('orders');
  const canSos = allowed('live_ops');

  // Real count of partners waiting for approval (public.partners).
  useEffect(() => {
    if (canVerify) void countPendingPartners().then(setPendingPartners);
  }, [canVerify]);

  // Paid visits waiting for a partner — live, for the sidebar badge.
  useEffect(() => {
    if (!canOrders) return;
    const refresh = debounce(() => void countNeedsAssignment().then(setNeedsAssignment));
    void countNeedsAssignment().then(setNeedsAssignment);
    const ch = supabase
      .channel(channelName('admin-needs-assignment'))
      .on('postgres_changes', { event: '*', schema: 'public', table: 'orders' }, refresh)
      .subscribe();
    return () => {
      refresh.cancel();
      void supabase.removeChannel(ch);
    };
  }, [canOrders]);

  // Open SOS alerts — live, for the sidebar badge and the alarm. A new open
  // alert sounds an alarm and (if allowed) raises a desktop notification,
  // wherever the admin is in the panel.
  useEffect(() => {
    if (!canSos) return;
    const refresh = debounce(() => void countOpenSos().then(setOpenSos), 200);
    void countOpenSos().then(setOpenSos);
    const ch = supabase
      .channel(channelName('admin-sos-watch'))
      .on('postgres_changes', { event: '*', schema: 'public', table: 'sos_alerts' }, (p) => {
        refresh();
        const a = p.new as Partial<SosAlert>;
        if (p.eventType === 'INSERT' && a.status === 'open') {
          playAlarm();
          desktopNotify(
            `SOS from a ${a.raised_as ?? 'user'}`,
            a.note || 'Open Live Shifts & SOS and call them now.',
            // This watcher only runs for accounts that may open Live Shifts & SOS.
            () => setSection('live_ops'),
          );
        }
      })
      .subscribe();
    return () => {
      refresh.cancel();
      void supabase.removeChannel(ch);
    };
  }, [canSos]);

  const openNotification = (n: NotificationRecord) => {
    if (n.kind === 'sos') setCurrentSection('live_ops');
    else if (n.order_id) setNotifOrder(n.order_id);
    else if (n.kind === 'payout') setCurrentSection('payouts');
  };

  const openOrders = (quick: OrdersQuick = 'all') => {
    setOrdersQuick(quick);
    setCurrentSection('orders');
  };

  const renderCurrentView = () => {
    switch (currentSection) {
      case 'overview':
        return <OverviewView onNavigate={setCurrentSection} onOpenOrders={openOrders} />;
      case 'orders':
        return <OrdersView key={ordersQuick} initialQuick={ordersQuick} />;
      case 'verification':
        return <PartnersView onCountChange={setPendingPartners} />;
      case 'equipment':
        return <EquipmentView />;
      case 'medicines':
        return <MedicinesView />;
      case 'coupons':
        return <CouponsView />;
      case 'content':
        return <SiteContentView />;
      case 'live_ops':
        return <LiveOperationsView />;
      case 'centres_beds':
        return <BedOccupancyView onOpenPartners={() => setCurrentSection('verification')} />;
      case 'payouts':
        return <PayoutsLedgerView onOpenOrders={() => openOrders('all')} />;
      case 'compliance':
        return <ComplianceView />;
      case 'analytics':
        return <AnalyticsView />;
      case 'services':
        return <ServicesCatalogView />;
      case 'team':
        return <TeamView />;
      case 'notifications':
        return <NotificationsView />;
      case 'customers':
        return <CustomersView />;
      case 'payment_test':
        return <PaymentTestView />;
      case 'support':
        return (
          <div>
            <div className="view-header-row">
              <div>
                <h1 className="view-title">Ops Helpdesk</h1>
                <p className="view-subtitle">Support requests from families and partners.</p>
              </div>
            </div>
            <EmptyState icon={LifeBuoy} title="No support requests yet">
              Tickets and call-backs from families and partners will appear here once bookings go live.
            </EmptyState>
          </div>
        );
      default:
        return <OverviewView onNavigate={setCurrentSection} onOpenOrders={openOrders} />;
    }
  };

  if (status !== 'admin' && status !== 'staff') {
    return <AdminLogin status={status} email={session?.user.email} onSignOut={signOut} />;
  }

  return (
    <div className="allcuro-admin-app-root">
      {/* Single Collapsible Left Sidebar */}
      <Sidebar
        currentSection={currentSection}
        onSelectSection={(sec) => {
          if (sec === 'orders') setOrdersQuick('all');
          setCurrentSection(sec);
        }}
        pendingVerifications={pendingPartners}
        needsAssignment={needsAssignment}
        openSos={openSos}
        isCollapsed={isSidebarCollapsed}
        onToggleCollapse={() => setIsSidebarCollapsed((prev) => !prev)}
        canOpen={allowed}
        isFullAdmin={status === 'admin'}
      />

      {/* Main Content Area */}
      <main className="allcuro-main-content">
        <Header
          onNewAction={() => setCurrentSection('verification')}
          adminEmail={session?.user.email ?? ''}
          adminUserId={session?.user.id ?? ''}
          onSignOut={signOut}
          onOpenNotification={openNotification}
        />

        <div className="allcuro-view-viewport">
          {canSos && openSos > 0 && currentSection !== 'live_ops' && (
            <button className="sos-banner sos-banner-global" onClick={() => setCurrentSection('live_ops')}>
              <Siren size={20} />
              <div>
                <b>
                  {openSos} open SOS alert{openSos === 1 ? '' : 's'}
                </b>
                <span> — open Live Shifts &amp; SOS to respond</span>
              </div>
              <ChevronRight size={18} />
            </button>
          )}
          {renderCurrentView()}
        </div>
      </main>
      {notifOrder && canOrders && <OrderDetail orderId={notifOrder} onClose={() => setNotifOrder(null)} />}
    </div>
  );
}

export default App;

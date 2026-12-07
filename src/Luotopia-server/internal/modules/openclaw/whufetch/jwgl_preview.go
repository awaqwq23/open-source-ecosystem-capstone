package whufetch

import (
	"context"
	"fmt"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"
)

// TimetableOccurrence 是课表展开后的一条上课安排（对应 App 课表导入的 ItemDraft 粒度）。
type TimetableOccurrence struct {
	Name           string   `json:"name"`
	Teacher        string   `json:"teacher"`
	Location       string   `json:"location"`
	Weekday        int      `json:"weekday"`
	WeekdayLabel   string   `json:"weekday_label"`
	Weeks          []int    `json:"weeks"`
	Sections       string   `json:"sections"`
	SectionStart   int      `json:"section_start"`
	SectionEnd     int      `json:"section_end"`
	StartTime      string   `json:"start_time"`
	EndTime        string   `json:"end_time"`
	CourseNo       string   `json:"course_no"`
	TeachingClass  string   `json:"teaching_class"`
	Nature         string   `json:"nature"`
	Notes          string   `json:"notes,omitempty"`
	Dates          []string `json:"dates,omitempty"`
}

type TimetablePreview struct {
	Year            int                   `json:"year"`
	Semester        int                   `json:"semester"`
	TermKey         string                `json:"term_key"`
	FirstWeekMonday string                `json:"first_week_monday,omitempty"`
	Total           int                   `json:"total"`
	Truncated       bool                  `json:"truncated"`
	Occurrences     []TimetableOccurrence `json:"occurrences"`
}

const timetablePreviewMaxOccurrences = 500

var (
	classPeriodGroupPattern = regexp.MustCompile(`^\s*第?\s*(\d+)(?:\s*[-~～—－]\s*(\d+))?\s*节?\s*$`)
	weekSegmentPattern      = regexp.MustCompile(`^第?\s*(\d+)(?:\s*[-~～—－至]\s*(\d+))?\s*周?\s*(?:[（(]?\s*([单双])\s*周?\s*[）)]?)?\s*周?$`)
	clockPattern            = regexp.MustCompile(`^(\d{1,2})[:：](\d{1,2})(?:[:：][0-5]\d)?$`)
)

// 与 App CoursePeriodSchedule 一致的节次时间表（分钟）。
var periodSchedule = [][2]int{
	{480, 525}, {530, 575}, {590, 635}, {640, 685}, {690, 735},
	{845, 890}, {895, 940}, {945, 990}, {1000, 1045},
	{1050, 1095}, {1110, 1155}, {1160, 1205}, {1210, 1255},
}

var weekdayLabels = map[int]string{1: "周一", 2: "周二", 3: "周三", 4: "周四", 5: "周五", 6: "周六", 7: "周日"}

type sectionRun struct {
	from int
	to   int
}

func parseClassPeriods(value string) []sectionRun {
	numbers := map[int]struct{}{}
	for _, group := range strings.FieldsFunc(value, func(r rune) bool {
		return r == ',' || r == '，' || r == ';' || r == '；' || r == '、'
	}) {
		match := classPeriodGroupPattern.FindStringSubmatch(group)
		if match == nil {
			return nil
		}
		from, err := strconv.Atoi(match[1])
		if err != nil {
			return nil
		}
		to := from
		if match[2] != "" {
			if parsed, err := strconv.Atoi(match[2]); err == nil {
				to = parsed
			}
		}
		if from < 1 || to < from || to > 13 {
			return nil
		}
		for i := from; i <= to; i++ {
			numbers[i] = struct{}{}
		}
	}
	if len(numbers) == 0 {
		return nil
	}
	sorted := make([]int, 0, len(numbers))
	for i := 1; i <= 13; i++ {
		if _, ok := numbers[i]; ok {
			sorted = append(sorted, i)
		}
	}
	runs := make([]sectionRun, 0, len(sorted))
	for i := 0; i < len(sorted); i++ {
		from := sorted[i]
		for i+1 < len(sorted) && sorted[i+1] == sorted[i]+1 {
			i++
		}
		runs = append(runs, sectionRun{from: from, to: sorted[i]})
	}
	return runs
}

func parseWeekNumbers(text string) []int {
	result := map[int]struct{}{}
	for _, segment := range strings.FieldsFunc(text, func(r rune) bool {
		return r == ',' || r == '，' || r == ';' || r == '；' || r == '、'
	}) {
		match := weekSegmentPattern.FindStringSubmatch(strings.TrimSpace(segment))
		if match == nil {
			return nil
		}
		start, err := strconv.Atoi(match[1])
		if err != nil {
			return nil
		}
		end := start
		if match[2] != "" {
			if parsed, err := strconv.Atoi(match[2]); err == nil {
				end = parsed
			}
		}
		if start < 1 || end < start || end > 60 {
			return nil
		}
		oddOnly := match[3] == "单"
		evenOnly := match[3] == "双"
		for week := start; week <= end; week++ {
			if oddOnly && week%2 == 0 {
				continue
			}
			if evenOnly && week%2 == 1 {
				continue
			}
			result[week] = struct{}{}
		}
	}
	weeks := make([]int, 0, len(result))
	for week := 1; week <= 60; week++ {
		if _, ok := result[week]; ok {
			weeks = append(weeks, week)
		}
	}
	return weeks
}

func parseClockMinute(text string) (int, bool) {
	match := clockPattern.FindStringSubmatch(strings.TrimSpace(text))
	if match == nil {
		return 0, false
	}
	hour, err1 := strconv.Atoi(match[1])
	minute, err2 := strconv.Atoi(match[2])
	if err1 != nil || err2 != nil || hour < 0 || hour > 23 || minute < 0 || minute > 59 {
		return 0, false
	}
	return hour*60 + minute, true
}

func parseWeekday(item map[string]any) (int, bool) {
	numeric := atoiOr(pickString(item, "xqj"), 0)
	if numeric >= 1 && numeric <= 7 {
		return numeric, true
	}
	text := pickString(item, "xqjmc", "xqj")
	switch {
	case strings.Contains(text, "一"):
		return 1, true
	case strings.Contains(text, "二"):
		return 2, true
	case strings.Contains(text, "三"):
		return 3, true
	case strings.Contains(text, "四"):
		return 4, true
	case strings.Contains(text, "五"):
		return 5, true
	case strings.Contains(text, "六"):
		return 6, true
	case strings.Contains(text, "日") || strings.Contains(text, "天") || strings.Contains(text, "七"):
		return 7, true
	}
	return 0, false
}

func clockLabel(minute int) string {
	return fmt.Sprintf("%02d:%02d", minute/60, minute%60)
}

func periodRange(from, to int) (int, int) {
	start := 480 + (from-1)*50
	end := start + 45
	if from >= 1 && from <= len(periodSchedule) {
		start = periodSchedule[from-1][0]
		end = periodSchedule[from-1][1]
	}
	if to >= from && to >= 1 && to <= len(periodSchedule) {
		end = periodSchedule[to-1][1]
	}
	if end <= start {
		end = start + 45
	}
	return start, end
}

func termKeyFor(year, semester int) string {
	return fmt.Sprintf("%d-%d-%d", year, year+1, semester)
}

// FetchTimetablePreview 展开教务 kbList 为逐条上课安排；firstWeekMonday 非空时附带每周日期。
func (c *Client) FetchTimetablePreview(ctx context.Context, userID string, year, semester int, firstWeekMonday string) (TimetablePreview, error) {
	casCookie, _, err := c.source.SessionCookies(ctx, userID)
	if err != nil {
		return TimetablePreview{}, err
	}
	client, err := c.authorizeEducation(ctx, casCookie)
	if err != nil {
		return TimetablePreview{}, err
	}
	form := url.Values{
		"validate": {generateValidate()},
		"xnm":      {strconv.Itoa(year)},
		"xqm":      {strconv.Itoa(mapSemester(semester))},
		"xzlx":     {"ck"},
	}
	decoded, err := c.postJWGL(ctx, client, timetablePath, form)
	if err != nil {
		return TimetablePreview{}, err
	}
	rawList, ok := decoded["kbList"].([]any)
	if !ok {
		return TimetablePreview{}, upstreamError("教务接口返回格式异常：未找到 kbList。")
	}

	preview := TimetablePreview{
		Year: year, Semester: semester, TermKey: termKeyFor(year, semester),
		FirstWeekMonday: firstWeekMonday,
	}
	var weekOne time.Time
	if firstWeekMonday != "" {
		if parsed, err := time.Parse("2006-01-02", firstWeekMonday); err == nil {
			weekOne = parsed
		}
	}

	for _, raw := range rawList {
		item, ok := raw.(map[string]any)
		if !ok {
			continue
		}
		name := pickString(item, "kcmc")
		weekday, weekdayOK := parseWeekday(item)
		weeks := parseWeekNumbers(pickString(item, "zcd", "zcmc", "zc"))
		if name == "" || !weekdayOK || len(weeks) == 0 {
			continue
		}
		runs := parseClassPeriods(pickString(item, "jcs", "jc", "jcsm"))
		startClock, hasStart := parseClockMinute(pickString(item, "kssj", "sksj_kssj"))
		endClock, hasEnd := parseClockMinute(pickString(item, "jssj", "sksj_jssj"))
		hasClock := hasStart && hasEnd && endClock > startClock
		if len(runs) == 0 && !hasClock {
			continue
		}
		courseNo := pickString(item, "kch", "kch_id")
		teachingClass := pickString(item, "jxbmc")
		nature := pickString(item, "kcxz", "kcxzmc")
		teacher := pickString(item, "xm")
		location := pickString(item, "cdmc")
		notes := pickString(item, "bz")

		if len(runs) == 0 {
			runs = []sectionRun{{from: 0, to: 0}}
		}
		for _, run := range runs {
			var startMinute, endMinute int
			if len(runs) == 1 && hasClock {
				startMinute, endMinute = startClock, endClock
			} else {
				startMinute, endMinute = periodRange(run.from, run.to)
			}
			sections := ""
			sectionStart, sectionEnd := run.from, run.to
			if run.from > 0 {
				sections = fmt.Sprintf("%d-%d", run.from, run.to)
			} else {
				sectionStart, sectionEnd = 0, 0
			}
			occurrence := TimetableOccurrence{
				Name: name, Teacher: teacher, Location: location,
				Weekday: weekday, WeekdayLabel: weekdayLabels[weekday],
				Weeks: weeks, Sections: sections,
				SectionStart: sectionStart, SectionEnd: sectionEnd,
				StartTime: clockLabel(startMinute), EndTime: clockLabel(endMinute),
				CourseNo: courseNo, TeachingClass: teachingClass, Nature: nature, Notes: notes,
			}
			if !weekOne.IsZero() {
				dates := make([]string, 0, len(weeks))
				for _, week := range weeks {
					date := weekOne.AddDate(0, 0, (week-1)*7+weekday-1)
					dates = append(dates, date.Format("2006-01-02"))
				}
				occurrence.Dates = dates
			}
			preview.Total++
			if len(preview.Occurrences) < timetablePreviewMaxOccurrences {
				preview.Occurrences = append(preview.Occurrences, occurrence)
			} else {
				preview.Truncated = true
			}
		}
	}
	return preview, nil
}
